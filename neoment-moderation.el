;;; neoment-moderation.el --- Room moderation for Neoment  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Douglas M.

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Moderation and administration of a joined room: invite, kick, ban
;; and unban users, change a member's power level, and change the
;; room's name, topic, avatar and history visibility.  Each action
;; checks the user's power level first, then prompts, sends the request
;; and reports the result.  The avatar is set from an image file or the
;; clipboard image, which is uploaded first, or removed.  The history
;; visibility is read from four choices; when it is not known yet, it
;; is fetched before the prompt.  The room buffer and the room info buffer
;; call these functions.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'neoment-client)
(require 'neoment-events)
(require 'neoment-http)
(require 'neoment-notify)

;; `neoment-media' requires `neoment-room', which requires this file, so
;; it is loaded when an avatar command runs.
(declare-function neoment-media--image-mimetype "neoment-media" (file))
(declare-function neoment-media-upload "neoment-media" (file callback &optional mimetype))
(declare-function neoment-media-clipboard-png "neoment-media" (file))
(declare-function neoment-room-info-refresh "neoment-room-info" (room-id))
(declare-function image-size "image.c" (spec &optional pixels frame))

;;;; Helpers

(defun neoment-moderation--member-label (room-id user-id)
  "Return USER-ID as prompts and messages name it in ROOM-ID.
See `neoment-member-label'."
  (neoment-member-label user-id room-id))

(defun neoment-moderation--room-name (room-id)
  "Return the display name of ROOM-ID."
  (neoment-room-display-name room-id))

(defun neoment-moderation--ensure-joined (room-id)
  "Return the joined room ROOM-ID.
When ROOM-ID is not a joined room, such as an invite or a preview, show
`Only available in joined rooms' and return nil."
  (or (and (stringp room-id) neoment--client (neoment-has-room room-id))
      (progn (neoment-notify--error "Only available in joined rooms")
             nil)))

(defun neoment-moderation--allowed-p (check)
  "Return non-nil when CHECK is t; otherwise show CHECK as an error.
CHECK is the result of a permission function: t or a refusal message."
  (or (eq check t)
      (progn (neoment-notify--error check) nil)))

(defun neoment-moderation--report-error (err action member room-id)
  "Show the error ERR of a moderation request.
ACTION names what failed, such as \"kick\".  MEMBER is the label of
the target, or nil for room settings.  ROOM-ID is the room.
`M_FORBIDDEN' gives \"Not allowed to ACTION MEMBER in ROOM: MESSAGE\";
other errors give \"Failed to ACTION MEMBER: ERROR\"."
  (let ((what (if member (format "%s %s" action member) action)))
    (neoment-notify--error
     (if (equal (plist-get err :errcode) "M_FORBIDDEN")
         (format "Not allowed to %s in %s: %s"
                 what (neoment-moderation--room-name room-id)
                 (neoment-http-error-message err))
       (format "Failed to %s: %s" what (neoment-http-error-message err))))))

;; Moderation user prompts name their candidates with
;; `neoment-known-display-name', which never fetches a profile: sorting
;; or annotating thousands of unnamed users must not start thousands of
;; requests.

(defconst neoment-moderation--invite-room-limit 50
  "Largest joined member count of a room whose members invite offers.
Members of direct chats are offered whatever the size.")

(defun neoment-moderation--named (pairs)
  "Return the users of PAIRS named and sorted for a prompt.
PAIRS is a list of (ID . SOURCE-ROOM-ID).  Return ((ID . NAME) ...),
where NAME is the known display name of ID in SOURCE-ROOM-ID, sorted
case-insensitively by NAME, then by ID.  Each name is computed once and
no profile is fetched."
  (let ((named (mapcar (lambda (pair)
                         (let* ((id (car pair))
                                (name (neoment-known-display-name id (cdr pair))))
                           (list (downcase name) id name)))
                       pairs)))
    (mapcar (lambda (entry) (cons (nth 1 entry) (nth 2 entry)))
            (sort named
                  (lambda (a b)
                    (if (equal (car a) (car b))
                        (string-lessp (nth 1 a) (nth 1 b))
                      (string-lessp (car a) (car b))))))))

(defun neoment-moderation--user-table (candidates)
  "Return a completion table over CANDIDATES, a list of (ID . NAME).
Candidates are the user ids; each is annotated with its NAME when it
differs from the id."
  (let ((ids (mapcar #'car candidates))
        (names (make-hash-table :test 'equal)))
    (dolist (candidate candidates)
      (puthash (car candidate) (cdr candidate) names))
    (let ((annotate (lambda (id)
                      (let ((name (gethash id names)))
                        (if (and (stringp name) (not (equal name id)))
                            (concat "  " name)
                          "")))))
      (lambda (string pred action)
        (if (eq action 'metadata)
            `(metadata (category . neoment-user)
                       (annotation-function . ,annotate))
          (complete-with-action action ids string pred))))))

(defun neoment-moderation--read-from (prompt candidates &optional require-match)
  "Read one of the users of CANDIDATES, a list of (ID . NAME), with PROMPT.
REQUIRE-MATCH is passed to `completing-read'.  Return the trimmed
answer, or nil when it is empty."
  (let ((answer (string-trim
                 (completing-read prompt
                                  (neoment-moderation--user-table candidates)
                                  nil require-match))))
    (and (not (string-empty-p answer)) answer)))

(defun neoment-moderation--in-room (room-id ids)
  "Return the user IDS paired with ROOM-ID as their source room."
  (mapcar (lambda (id) (cons id room-id)) ids))

(defun neoment-moderation--member-candidates (room-id &optional include-self)
  "Return the joined members of ROOM-ID as ((ID . NAME) ...), sorted by name.
The user is left out unless INCLUDE-SELF."
  (let* ((room (neoment-has-room room-id))
         (user (neoment-user-id))
         (ids (and room (neoment-room-members-list room))))
    (neoment-moderation--named
     (neoment-moderation--in-room
      room-id (if include-self ids (remove user ids))))))

(defun neoment-moderation--read-member (room-id prompt &optional include-self)
  "Read a joined member of ROOM-ID with `completing-read' and PROMPT.
The user is offered only with INCLUDE-SELF.  Return the user id, or
nil when the room has no member to offer."
  (let ((candidates (neoment-moderation--member-candidates room-id include-self)))
    (if (null candidates)
        (progn (neoment-notify--message
                (format "No other members in %s"
                        (neoment-moderation--room-name room-id)))
               nil)
      (neoment-moderation--read-from prompt candidates t))))

(defun neoment-moderation--invite-source-p (room)
  "Return non-nil when the joined members of ROOM are offered by invite.
ROOM is a direct chat or has at most
`neoment-moderation--invite-room-limit' joined members.  Its size is the
larger of its joined member count and its loaded members, so a lazily
loaded large room is not taken for a small one."
  (or (neoment-room-is-direct room)
      (<= (max (or (neoment-room-joined-member-count room) 0)
               (hash-table-count (neoment-room-members room)))
          neoment-moderation--invite-room-limit)))

(defun neoment-moderation--invite-candidates (room-id)
  "Return the users to offer when inviting to ROOM-ID as ((ID . NAME) ...).
They are the joined members of the other joined rooms that are direct
chats or small (see `neoment-moderation--invite-source-p'), except the
user and the joined members of ROOM-ID.  Each is named from the first
room that names it, else the first room it was found in."
  (let ((room (neoment-has-room room-id))
        (user (neoment-user-id))
        (sources (make-hash-table :test 'equal))
        ids)
    (dolist (r (neoment-rooms))
      (let ((r-id (neoment-room-id r)))
        (when (and (not (equal r-id room-id))
                   (neoment-moderation--invite-source-p r))
          (dolist (id (neoment-room-members-list r))
            (unless (or (equal id user)
                        (and room (gethash id (neoment-room-members room))))
              (let ((source (gethash id sources)))
                (cond
                 ((null source)
                  (push id ids)
                  (puthash id r-id sources))
                 ((and (not (neoment--room-member-name id source))
                       (neoment--room-member-name id r-id))
                  (puthash id r-id sources)))))))))
    (neoment-moderation--named
     (mapcar (lambda (id) (cons id (gethash id sources))) (nreverse ids)))))

(defun neoment-moderation--read-user (room-id)
  "Read a user id to invite to ROOM-ID with `completing-read'.
The users of `neoment-moderation--invite-candidates' are offered, and
any typed id is accepted.  Return the trimmed answer, or nil when empty."
  (neoment-moderation--read-from "Invite user: "
                                 (neoment-moderation--invite-candidates room-id)))

(defun neoment-moderation--user-id-p (string)
  "Return non-nil when STRING looks like a Matrix user id."
  (and (stringp string) (string-match-p "\\`@[^:]+:.+\\'" string)))

;;;; Prompts from callbacks

(defun neoment-moderation--prompt-later (function)
  "Call FUNCTION, which prompts, from the command loop.
HTTP callbacks run outside the command loop, where prompting is
unreliable, so the prompt waits for it.  Quitting (\\[keyboard-quit])
cancels silently; any other error, such as another minibuffer being
active, is shown and cancels too."
  (neoment--defer
   (lambda ()
     (condition-case err
         (funcall function)
       (quit nil)
       (error (neoment-notify--error (error-message-string err)))))))

;;;; Members fetch

(defun neoment-moderation-fetch-members (room-id &optional callback)
  "Fetch the invited and banned users of ROOM-ID, then call CALLBACK.
Only the `invite' and `ban' memberships are asked for, not the joined
members.  The answer replaces the invited and banned users of the
room, except users whose membership a live event changed after the
request started: the snapshot is older than such a change and must
not undo it.  Display names are stored at timestamp 0, without
replacing a name set by a live event while the request was in flight.
CALLBACK, when non-nil, is called once with the result, on success and
on failure."
  (let ((started (neoment--now-ms)))
    (neoment-api-room-members
     room-id '("invite" "ban")
     (lambda (result)
       (let ((room (neoment-has-room room-id)))
         (when (and room (not (plist-get result :error)))
           (neoment-moderation--apply-members room (plist-get result :ok) started)))
       (when callback (funcall callback result))))))

(defun neoment-moderation--apply-members (room events started)
  "Replace the invited and banned users of ROOM with those of EVENTS.
EVENTS are the `m.room.member' events of a snapshot requested at
STARTED, in ms.  A user whose membership changed live since STARTED
keeps the membership the live event gave."
  (let ((names (neoment-room-member-names room))
        (live (lambda (user)
                (neoment-room-membership-changed-since-p room user started))))
    (dolist (user (append (neoment-room-invited-list room)
                          (neoment-room-banned-list room)))
      (unless (funcall live user)
        (remhash user (neoment-room-invited room))
        (remhash user (neoment-room-banned room))))
    (dolist (event events)
      (let* ((user (alist-get 'state_key event))
             (content (alist-get 'content event))
             (content (and (consp content) content))
             (membership (alist-get 'membership content))
             (name (alist-get 'displayname content))
             (old (and (stringp user) (gethash user names))))
        (when (and (stringp user) (member membership '("invite" "ban"))
                   (not (funcall live user)))
          (neoment-room-set-membership room user membership)
          (when (and (stringp name)
                     (not (and old (> (or (cdr old) 0) started))))
            (puthash user (cons name 0) names)))))))

;;;; Membership actions

(defun neoment-moderation--target (room-id user-id prompt &optional include-self)
  "Return USER-ID, or read a member of ROOM-ID with PROMPT when nil.
INCLUDE-SELF offers the user too."
  (or user-id (neoment-moderation--read-member room-id prompt include-self)))

(defun neoment-moderation-invite (room-id &optional user-id)
  "Invite USER-ID to the joined room ROOM-ID.
With USER-ID nil, read it with `completing-read'."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p (neoment-room-can-invite-p room))
      (let ((user (or user-id (neoment-moderation--read-user room-id)))
            (room-name (neoment-moderation--room-name room-id)))
        (cond
         ((null user) nil)
         ((not (neoment-moderation--user-id-p user))
          (neoment-notify--error (format "Not a user id: %s" user)))
         ((neoment-room-is-member-p room-id user)
          (neoment-notify--error
           (format "%s is already in %s"
                   (neoment-moderation--member-label room-id user) room-name)))
         (t
          (let ((label (neoment-moderation--member-label room-id user)))
            (neoment-api-invite
             room-id user
             (lambda (result)
               (if-let* ((err (plist-get result :error)))
                   (neoment-moderation--report-error err "invite" label room-id)
                 (neoment-notify--message
                  (format "Invited %s to %s" label room-name))))))))))))

(defun neoment-moderation-kick (room-id &optional user-id)
  "Kick USER-ID from the joined room ROOM-ID, after a confirmation.
For an invited USER-ID, revoke the invitation.  With USER-ID nil, read
a member with `completing-read'."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p (neoment-room-can-kick-p room nil))
      (when-let* ((user (neoment-moderation--target room-id user-id "Kick member: ")))
        (when (neoment-moderation--allowed-p (neoment-room-can-kick-p room user))
          (let* ((label (neoment-moderation--member-label room-id user))
                 (room-name (neoment-moderation--room-name room-id))
                 (invited (equal (neoment-room-membership room user) "invite")))
            (when (y-or-n-p (if invited
                                (format "Revoke the invitation of %s to %s? "
                                        label room-name)
                              (format "Kick %s from %s? " label room-name)))
              (let ((reason (read-string "Reason (optional): ")))
                (neoment-api-kick
                 room-id user reason
                 (lambda (result)
                   (if-let* ((err (plist-get result :error)))
                       (neoment-moderation--report-error err "kick" label room-id)
                     (neoment-notify--message
                      (if invited
                          (format "Revoked the invitation of %s" label)
                        (format "Kicked %s from %s" label room-name))))))))))))))

(defun neoment-moderation-ban (room-id &optional user-id)
  "Ban USER-ID from the joined room ROOM-ID, after a confirmation.
With USER-ID nil, read a member with `completing-read'."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p (neoment-room-can-ban-p room nil))
      (when-let* ((user (neoment-moderation--target room-id user-id "Ban member: ")))
        (when (neoment-moderation--allowed-p (neoment-room-can-ban-p room user))
          (let ((label (neoment-moderation--member-label room-id user))
                (room-name (neoment-moderation--room-name room-id)))
            (when (y-or-n-p (format "Ban %s from %s? " label room-name))
              (let ((reason (read-string "Reason (optional): ")))
                (neoment-api-ban
                 room-id user reason
                 (lambda (result)
                   (if-let* ((err (plist-get result :error)))
                       (neoment-moderation--report-error err "ban" label room-id)
                     (neoment-notify--message
                      (format "Banned %s from %s" label room-name)))))))))))))

(defun neoment-moderation--send-unban (room room-id user)
  "Unban USER in ROOM, whose id is ROOM-ID, after the permission check."
  (when (neoment-moderation--allowed-p (neoment-room-can-unban-p room user))
    (let ((label (neoment-moderation--member-label room-id user))
          (room-name (neoment-moderation--room-name room-id)))
      (neoment-api-unban
       room-id user
       (lambda (result)
         (if-let* ((err (plist-get result :error)))
             (neoment-moderation--report-error err "unban" label room-id)
           (neoment-notify--message
            (format "Unbanned %s in %s" label room-name))))))))

(defun neoment-moderation--read-banned (room room-id)
  "Read one of the banned users of ROOM, whose id is ROOM-ID, and unban it."
  (let ((banned (neoment-room-banned-list (or (neoment-has-room room-id) room))))
    (if (null banned)
        (neoment-notify--message
         (format "No banned users in %s" (neoment-moderation--room-name room-id)))
      (when-let* ((user (neoment-moderation--read-from
                         "Unban user: "
                         (neoment-moderation--named
                          (neoment-moderation--in-room room-id banned))
                         t)))
        (neoment-moderation--send-unban room room-id user)))))

(defun neoment-moderation-unban (room-id &optional user-id)
  "Unban USER-ID in the joined room ROOM-ID.
With USER-ID nil, fetch the invited and banned users of the room, then
read one of its banned users with `completing-read', from the command
loop.  When the fetch fails, the users already known as banned are
offered."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p (neoment-room-can-unban-p room nil))
      (if user-id
          (neoment-moderation--send-unban room room-id user-id)
        (neoment-moderation-fetch-members
         room-id
         (lambda (_result)
           (neoment-moderation--prompt-later
            (lambda ()
              (when-let* ((room (neoment-has-room room-id)))
                (neoment-moderation--read-banned room room-id))))))))))

;;;; Power levels

(defun neoment-moderation--read-level (label current default)
  "Read the new power level of the member LABEL, now at CURRENT.
DEFAULT is the room's `users_default'.  Return an integer, or nil."
  (let* ((choices `(("Admin (100)" . 100)
                    ("Moderator (50)" . 50)
                    (,(format "Default (%d)" default) . ,default)
                    ("Custom..." . custom)))
         (choice (completing-read (format "Power level for %s (now %d): "
                                          label current)
                                  (mapcar #'car choices) nil t))
         (level (cdr (assoc choice choices))))
    (if (eq level 'custom)
        (let ((n (read-number "Power level: ")))
          (if (integerp n)
              n
            (neoment-notify--error (format "Not an integer: %s" n))
            nil))
      level)))

(defun neoment-moderation--content-with-level (content user-id level default)
  "Return a copy of the power levels CONTENT with USER-ID at LEVEL.
CONTENT is the parsed `m.room.power_levels' content.  The `users'
entry of USER-ID is set to LEVEL, or removed when LEVEL equals
DEFAULT; every other key is kept as it was, in its place.  The content
has no array fields, so the nil that `neoment-json-decode' gives for
empty objects encodes back to the same JSON."
  (let* ((key (intern user-id))
         (users (copy-alist (let ((u (alist-get 'users content)))
                              (and (consp u) u))))
         (users (if (= level default)
                    (assq-delete-all key users)
                  (if (assq key users)
                      (progn (setcdr (assq key users) level) users)
                    (append users (list (cons key level))))))
         (content (copy-alist content)))
    (if (assq 'users content)
        (progn (setcdr (assq 'users content) users) content)
      (append content (list (cons 'users users))))))

(defun neoment-moderation--confirm-level (room-id user-id level own)
  "Ask before an irreversible power level change, when it is one.
USER-ID in ROOM-ID gets LEVEL; OWN is the user's level.  Return
non-nil to go on.  A creator user is never asked."
  (let ((warning " You will not be able to undo this. "))
    (cond
     ((eq own 'creator) t)
     ((equal user-id (neoment-user-id))
      (or (>= level own)
          (yes-or-no-p
           (concat (format "Lower your own power level from %d to %d?" own level)
                   warning))))
     ((= level own)
      (yes-or-no-p
       (concat (format "Give %s your own power level (%d)?"
                       (neoment-moderation--member-label room-id user-id) level)
               warning)))
     (t t))))

(defun neoment-moderation--apply-level (room room-id user-id content)
  "Read and send the new power level of USER-ID in ROOM.
ROOM-ID is the id of ROOM, CONTENT the current `m.room.power_levels'
content fetched from the server."
  (let* ((levels (neoment-power-levels-from-content content))
         (creators (neoment-room-creators room))
         (label (neoment-moderation--member-label room-id user-id))
         (room-name (neoment-moderation--room-name room-id)))
    (when (neoment-moderation--allowed-p
           (neoment-room-can-set-level-p room user-id nil levels))
      (let* ((current (neoment--levels-member-level levels creators user-id))
             (own (neoment--levels-member-level levels creators (neoment-user-id)))
             (default (or (plist-get levels :users-default) 0))
             (level (neoment-moderation--read-level label current default)))
        (cond
         ((null level) nil)
         ((= level current)
          (neoment-notify--message
           (format "%s already has power level %d" label current)))
         ((not (neoment-moderation--allowed-p
                (neoment-room-can-set-level-p room user-id level levels)))
          nil)
         ((not (neoment-moderation--confirm-level room-id user-id level own))
          nil)
         (t
          (let ((new (neoment-moderation--content-with-level
                      content user-id level default)))
            (neoment-api-send-state
             room-id "m.room.power_levels" "" new
             (lambda (result)
               (if-let* ((err (plist-get result :error)))
                   (neoment-moderation--report-error
                    err "set the power level of" label room-id)
                 (when-let* ((room (neoment-has-room room-id)))
                   (setf (neoment-room-power-levels room)
                         (neoment-power-levels-from-content new))
                   (neoment-client-mark-room-changed room-id))
                 (neoment-notify--message
                  (format "Set the power level of %s to %d in %s"
                          label level room-name))))))))))))

(defun neoment-moderation-set-power-level (room-id &optional user-id)
  "Change the power level of USER-ID in the joined room ROOM-ID.
With USER-ID nil, read a member (the user included) with
`completing-read'.  The current power levels content is fetched first;
the checks use it, and only the member's `users' entry changes in the
content sent back.  The level is read from the command loop, once the
content has arrived."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p (neoment-room-can-set-level-p room nil nil))
      (when-let* ((user (neoment-moderation--target
                         room-id user-id "Set power level of: " t)))
        (neoment-api-request
         'get (neoment-api-room-path room-id "state" "m.room.power_levels" "")
         :callback
         (lambda (result)
           (let ((err (plist-get result :error))
                 (room (neoment-has-room room-id)))
             (cond
              ((null room) nil)
              ((eql (plist-get err :status) 404)
               (neoment-notify--error
                (format "%s has no power levels to change"
                        (neoment-moderation--room-name room-id))))
              (err
               (neoment-moderation--report-error
                err "set the power level of"
                (neoment-moderation--member-label room-id user) room-id))
              (t
               (let ((content (plist-get result :ok)))
                 (neoment-moderation--prompt-later
                  (lambda ()
                    (when-let* ((room (neoment-has-room room-id)))
                      (neoment-moderation--apply-level
                       room room-id user (and (consp content) content)))))))))))))))

;;;; Room settings

(defun neoment-moderation--state-check (room event-type action)
  "Return t when the user may send the state EVENT-TYPE in ROOM.
Otherwise return \"You need power level N to ACTION in ROOM\"."
  (if (neoment-room-can-send-state-p room event-type)
      t
    (format "You need power level %d to %s in %s"
            (neoment--levels-state-level (neoment-room-power-levels room) event-type)
            action (neoment-moderation--room-name (neoment-room-id room)))))

(defun neoment-moderation--set-state-text (room-id spec)
  "Read and send a text state event of the joined room ROOM-ID.
SPEC is a plist: :type the event type, :key the content key, :action
the permission wording, :prompt, :current a function of the room
returning the current value, and :done the success message."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p
           (neoment-moderation--state-check room (plist-get spec :type)
                                            (plist-get spec :action)))
      (let* ((current (or (funcall (plist-get spec :current) room) ""))
             (value (read-string (plist-get spec :prompt) current)))
        (unless (equal value current)
          (neoment-api-send-state
           room-id (plist-get spec :type) ""
           (list (cons (plist-get spec :key) value))
           (lambda (result)
             (if-let* ((err (plist-get result :error)))
                 (neoment-moderation--report-error
                  err (plist-get spec :action) nil room-id)
               (neoment-notify--message (plist-get spec :done))))))))))

(defun neoment-moderation-set-name (room-id)
  "Change the name of the joined room ROOM-ID."
  (neoment-moderation--set-state-text
   room-id
   (list :type "m.room.name" :key 'name :action "change the name"
         :prompt "Room name: " :done "Room name changed"
         :current (lambda (room)
                    (let ((name (neoment-room-name room)))
                      (if (equal name (neoment-room-id room)) "" name))))))

(defun neoment-moderation-set-topic (room-id)
  "Change the topic of the joined room ROOM-ID."
  (neoment-moderation--set-state-text
   room-id
   (list :type "m.room.topic" :key 'topic :action "change the topic"
         :prompt "Room topic: " :done "Room topic changed"
         :current #'neoment-room-topic)))

;;;; History visibility

(defconst neoment-moderation-history-visibility-choices
  '(("world_readable" . "Anyone, even without joining")
    ("shared" . "Members, all history")
    ("invited" . "Members, since they were invited")
    ("joined" . "Members, since they joined"))
  "History visibility values of a room and their labels, as (VALUE . LABEL).")

(defun neoment-moderation-history-visibility-label (value)
  "Return the label of the history visibility VALUE.
A value without a label is returned as is, and nil gives \"Unknown\"."
  (cond ((null value) "Unknown")
        ((cdr (assoc value neoment-moderation-history-visibility-choices)))
        (t value)))

(defun neoment-moderation--fetch-history-visibility (room-id callback)
  "Fetch the history visibility of the joined room ROOM-ID.
On success or a 404, which means the default \"shared\", record the
value in the room unless it became known meanwhile, such as from a
sync, and re-render the room's open room info buffer.  Then call
CALLBACK with the result plist of the request; on any other error
nothing is recorded."
  (neoment-api-request
   'get (neoment-api-room-path room-id "state" "m.room.history_visibility" "")
   :callback
   (lambda (result)
     (let ((err (plist-get result :error))
           (room (neoment-has-room room-id)))
       (when (and room (null (neoment-room-history-visibility room))
                  (or (null err) (eql (plist-get err :status) 404)))
         (let ((content (and (null err) (plist-get result :ok))))
           (setf (neoment-room-history-visibility room)
                 (or (neoment-events--non-empty-string
                      (and (consp content) (alist-get 'history_visibility content)))
                     "shared"))
           (when (fboundp 'neoment-room-info-refresh)
             (neoment-room-info-refresh room-id))))
       (funcall callback result)))))

(defun neoment-moderation--history-visibility-table ()
  "Return a completion table of the history visibility labels.
Its metadata keeps the labels in their defined order."
  (let ((labels (mapcar #'cdr neoment-moderation-history-visibility-choices)))
    (lambda (string pred action)
      (if (eq action 'metadata)
          '(metadata (display-sort-function . identity)
                     (cycle-sort-function . identity))
        (complete-with-action action labels string pred)))))

(defun neoment-moderation--read-history-visibility (room-id)
  "Read and send a new history visibility for the joined room ROOM-ID.
The current value's label is the default; picking it, or an empty
answer with no default, sends nothing and says so."
  (when-let* ((room (neoment-has-room room-id)))
    (let* ((current (neoment-room-history-visibility room))
           (default (cdr (assoc current neoment-moderation-history-visibility-choices)))
           (label (completing-read
                   (format-prompt "Earlier messages keep their visibility. \
Who can read messages sent from now on?" default)
                   (neoment-moderation--history-visibility-table)
                   nil t nil nil default))
           (value (car (rassoc label neoment-moderation-history-visibility-choices))))
      (if (or (null value) (equal value current))
          (neoment-notify--message
           (format "History visibility unchanged: %s"
                   (neoment-moderation-history-visibility-label current)))
        (neoment-api-send-state
         room-id "m.room.history_visibility" ""
         `((history_visibility . ,value))
         (lambda (result)
           (if-let* ((err (plist-get result :error)))
               (neoment-moderation--report-error
                err "change the history visibility" nil room-id)
             (when-let* ((room (neoment-has-room room-id)))
               (setf (neoment-room-history-visibility room) value))
             (neoment-client-mark-room-changed room-id)
             (when (fboundp 'neoment-room-info-refresh)
               (neoment-room-info-refresh room-id))
             (neoment-notify--message
              (format "History visibility changed: %s" label)))))))))

(defun neoment-moderation-set-history-visibility (room-id)
  "Change who can read the history of the joined room ROOM-ID.
The choice is read with `completing-read' and only applies to messages
sent from now on.  When the current value is not known it is fetched
first, and the choice is read once it arrives."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p
           (neoment-moderation--state-check room "m.room.history_visibility"
                                            "change the history visibility"))
      (if (neoment-room-history-visibility room)
          (neoment-moderation--read-history-visibility room-id)
        (neoment-moderation--fetch-history-visibility
         room-id
         (lambda (result)
           (let ((err (plist-get result :error)))
             (cond
              ((null (neoment-has-room room-id)) nil)
              ((and err (not (eql (plist-get err :status) 404)))
               (neoment-moderation--report-error
                err "read the history visibility" nil room-id))
              (t
               (neoment-moderation--prompt-later
                (lambda ()
                  (neoment-moderation--read-history-visibility room-id))))))))))))

;;;; Room avatar

(defun neoment-moderation--avatar-room (room-id)
  "Return the joined room ROOM-ID when the user may change its avatar.
Otherwise show why and return nil."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (and (neoment-moderation--allowed-p
          (neoment-moderation--state-check room "m.room.avatar" "change the avatar"))
         room)))

(defun neoment-moderation--image-dimensions (file)
  "Return (WIDTH . HEIGHT) of the image FILE in pixels, or nil.
Nil when the frame cannot show images or Emacs cannot measure FILE."
  (when (display-graphic-p)
    ;; `:scale 1' keeps `create-image' from applying the display scaling
    ;; (`image-scaling-factor'), so the size is that of the file itself.
    (let ((size (ignore-errors (image-size (create-image file nil nil :scale 1) t))))
      (and (consp size) (natnump (car size)) (natnump (cdr size))
           (> (car size) 0) (> (cdr size) 0)
           size))))

(defun neoment-moderation--avatar-changed (room-id url done)
  "Record URL as the avatar of ROOM-ID, re-render it and show DONE.
URL is nil when the avatar was removed."
  (when-let* ((room (neoment-has-room room-id)))
    (setf (neoment-room-avatar-url room) url))
  (neoment-client-mark-room-changed room-id)
  (when (fboundp 'neoment-room-info-refresh)
    (neoment-room-info-refresh room-id))
  (neoment-notify--message done))

(defun neoment-moderation--send-avatar (room-id content url done)
  "Send the `m.room.avatar' CONTENT of ROOM-ID.
On success the avatar becomes URL and DONE is shown."
  (neoment-api-send-state
   room-id "m.room.avatar" "" content
   (lambda (result)
     (if-let* ((err (plist-get result :error)))
         (neoment-moderation--report-error err "change the avatar" nil room-id)
       (neoment-moderation--avatar-changed room-id url done)))))

(defun neoment-moderation--upload-avatar (room-id file &optional cleanup)
  "Upload the image FILE and make it the avatar of ROOM-ID.
The mimetype comes from the content of FILE; a file that is not an image
gives `Not an image: NAME' and nothing is sent.  CLEANUP, when non-nil,
is called once, after the upload has answered, the check failed or
starting the upload signaled an error."
  (require 'neoment-media)
  (let ((cleaned nil))
    (cl-flet ((clean () (when (and cleanup (not cleaned))
                          (setq cleaned t)
                          (funcall cleanup))))
      (condition-case err
          (let ((mimetype (neoment-media--image-mimetype file)))
            (if (null mimetype)
                (progn
                  (clean)
                  (neoment-notify--error
                   (concat "Not an image: " (file-name-nondirectory file))))
              (let* ((dimensions (neoment-moderation--image-dimensions file))
                     (info `((mimetype . ,mimetype)
                             (size . ,(file-attribute-size (file-attributes file)))
                             ,@(and dimensions
                                    `((w . ,(car dimensions))
                                      (h . ,(cdr dimensions)))))))
                (neoment-media-upload
                 file
                 (lambda (result)
                   (clean)
                   (let ((url (plist-get (plist-get result :ok) :url)))
                     (cond
                      ((plist-get result :error)
                       (neoment-notify--error
                        (concat "Failed to upload the avatar: "
                                (neoment-http-error-message
                                 (plist-get result :error)))))
                      ((not (neoment-events-mxc-p url))
                       (neoment-notify--error
                        "Failed to upload the avatar: no content URI"))
                      (t
                       (neoment-moderation--send-avatar
                        room-id `((url . ,url) (info . ,info)) url
                        "Room avatar changed")))))
                 mimetype))))
        (error (clean)
               (signal (car err) (cdr err)))))))

(defun neoment-moderation-set-avatar (room-id)
  "Set the avatar of the joined room ROOM-ID from an image file.
The file is read with `read-file-name', uploaded, and sent as the
`m.room.avatar' state event."
  (when (neoment-moderation--avatar-room room-id)
    (let ((file (expand-file-name (read-file-name "Avatar image: " nil nil t))))
      (cond
       ((not (file-exists-p file))
        (neoment-notify--error (concat "File does not exist: " file)))
       ((not (file-regular-p file))
        (neoment-notify--error (concat "Not a file: " file)))
       (t (neoment-moderation--upload-avatar room-id file))))))

(defun neoment-moderation-set-avatar-from-clipboard (room-id)
  "Set the avatar of the joined room ROOM-ID from the clipboard image.
The image is saved to a temporary PNG file, deleted once uploaded."
  (when (neoment-moderation--avatar-room room-id)
    (require 'neoment-media)
    (let* ((file (make-temp-file "neoment-avatar-" nil ".png"))
           (error-message (neoment-media-clipboard-png file)))
      (if error-message
          (progn (ignore-errors (delete-file file))
                 (neoment-notify--error error-message))
        (neoment-moderation--upload-avatar
         room-id file (lambda () (ignore-errors (delete-file file))))))))

(defun neoment-moderation--has-avatar-p (url)
  "Return non-nil when the avatar URL is set, mxc:// or not."
  (and (stringp url) (not (string-empty-p url))))

(defun neoment-moderation-remove-avatar (room-id)
  "Remove the avatar of the joined room ROOM-ID, after confirming."
  (when-let* ((room (neoment-moderation--avatar-room room-id)))
    (let ((name (neoment-moderation--room-name room-id)))
      (cond
       ;; Any avatar URL can be removed, even one that is not mxc://
       ;; and so cannot be shown.
       ((not (neoment-moderation--has-avatar-p (neoment-room-avatar-url room)))
        (neoment-notify--message (format "%s has no avatar" name)))
       ((y-or-n-p (format "Remove the avatar of %s? " name))
        (neoment-moderation--send-avatar room-id nil nil "Room avatar removed"))))))

(provide 'neoment-moderation)
;;; neoment-moderation.el ends here
