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
;; and unban users, change a member's power level, change the level
;; the room requires for each action (its permissions) or make it
;; read-only, and change the room's name, topic, avatar, join rule,
;; history visibility and guest access.  Each action checks the user's
;; power level first, then prompts, sends the request and reports the
;; result.  The avatar is set from an image file or the clipboard
;; image, which is uploaded first, or removed.  The join rule is
;; chosen among those the room version supports; the restricted rules
;; also take the spaces whose members may join, and a room made public
;; is offered for the room directory.  Power levels and permissions
;; are changed on the power-levels content fetched just before, with
;; only the changed key edited.  The history visibility is read from
;; four choices and the guest access from two (guests only get in
;; without an invite while the room is public); when either is not
;; known yet, it is fetched before the prompt.  Local addresses are
;; added on the user's server and removed; the published addresses
;; (the main address and the alternatives of `m.room.canonical_alias')
;; are fetched before every change, so that a stale value is never
;; sent back.  The room can be published in, or removed from, the room
;; directory of the user's server.  The room can be upgraded to another
;; room version, chosen among those the server's capabilities list.
;; The room buffer and the room info buffer call these functions.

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
(declare-function neoment-media-upload "neoment-media"
                  (file callback &optional mimetype send-function))
(declare-function neoment-media-clipboard-png "neoment-media" (file))
(declare-function neoment-rooms-open-room-when-free "neoment-rooms"
                  (room-id &optional is-space name))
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
  "Read a user id or name to invite to ROOM-ID with `completing-read'.
The users of `neoment-moderation--invite-candidates' are offered, and
any text is accepted: an answer that is not a user id is searched in
the user directory by `neoment-moderation-invite'.  Return the trimmed
answer, or nil when empty."
  (neoment-moderation--read-from "Invite user: "
                                 (neoment-moderation--invite-candidates room-id)))

(defun neoment-moderation--user-id-p (string)
  "Return non-nil when STRING looks like a Matrix user id."
  (and (stringp string) (string-match-p "\\`@[^:]+:.+\\'" string)))

;;;; User directory

(defconst neoment-moderation--directory-limit 20
  "Largest number of users asked from the user directory per search.")

(defun neoment-moderation--search-term (text)
  "Return the user directory search term of TEXT, or nil.
TEXT is trimmed and one leading @ dropped, so that a partial id such as
@carol searches carol.  Return nil when nothing is left."
  (when (stringp text)
    (let ((term (string-trim text)))
      (when (string-prefix-p "@" term)
        (setq term (string-trim (substring term 1))))
      (and (not (string-empty-p term)) term))))

(defun neoment-moderation--directory-candidates (response &optional exclude)
  "Return the users of the user directory RESPONSE as ((ID . NAME) ...).
The users keep the order of the server, which ranks them.  When
`results' is not a JSON array, no user is returned.  A result that is
not a JSON object, or whose `user_id' is not a user id, is dropped, as
are the user, repeated ids and the ids for which the predicate EXCLUDE,
when non-nil, returns non-nil.  NAME is the `display_name' when it is
a non-empty string, else nil."
  (let ((results (and (consp response) (alist-get 'results response)))
        (user (neoment-user-id))
        (seen (make-hash-table :test 'equal))
        candidates)
    (when (and (proper-list-p results)
               (not (neoment-json--alist-p results)))
      (dolist (result results)
        (when (neoment-json--alist-p result)
          (let ((id (alist-get 'user_id result))
                (name (alist-get 'display_name result)))
            (when (and (neoment-moderation--user-id-p id)
                       (not (equal id user))
                       (not (gethash id seen))
                       (not (and exclude (funcall exclude id))))
              (puthash id t seen)
              (push (cons id (and (stringp name) (not (string-empty-p name)) name))
                    candidates))))))
    (nreverse candidates)))

(defun neoment-moderation--remember-names (candidates)
  "Record the names of CANDIDATES, a list of (ID . NAME), when unknown.
See `neoment-remember-display-name'.  When any name was recorded, the
open buffers are told so that they show it."
  (let ((stored nil))
    (dolist (candidate candidates)
      (when (neoment-remember-display-name (car candidate) (cdr candidate))
        (setq stored t)))
    (when stored
      (neoment-client-mark-room-changed nil))))

(defun neoment-moderation-search-user (term label exclude on-pick
                                            &optional on-miss on-blank)
  "Search the user directory for TERM and read one of the users found.
The users are filtered by `neoment-moderation--directory-candidates'
with the predicate EXCLUDE, and read from the command loop with the
prompt \"LABEL: \", or \"LABEL (more matches, refine the search): \"
when the server found more.  Any typed text is accepted; the trimmed
non-blank answer is passed to ON-PICK.  A blank answer calls ON-BLANK
with no argument when it is non-nil, else does nothing; quitting calls
neither.  Names of the users found are recorded when unknown, and no
profile is fetched.
When nobody is found, or the request fails, the message is shown; with
ON-MISS non-nil, ON-MISS is called with it from the command loop
instead."
  (neoment-notify--message (format "Searching users for \"%s\"..." term))
  (neoment-api-search-users
   :term term :limit neoment-moderation--directory-limit
   :callback
   (lambda (result)
     (let* ((err (plist-get result :error))
            (response (plist-get result :ok))
            (candidates (and (not err)
                             (neoment-moderation--directory-candidates
                              response exclude)))
            (miss (cond
                   (err (format "Failed to search users: %s"
                                (neoment-http-error-message err)))
                   ((null candidates)
                    (format "No users found for \"%s\"" term)))))
       (cond
        ((and miss on-miss)
         (neoment-moderation--prompt-later (lambda () (funcall on-miss miss))))
        (err (neoment-notify--error miss))
        (miss (neoment-notify--message miss))
        (t
         (neoment-moderation--remember-names candidates)
         (let ((prompt (format (if (eq (alist-get 'limited response) t)
                                   "%s (more matches, refine the search): "
                                 "%s: ")
                               label)))
           (neoment-moderation--prompt-later
            (lambda ()
              (let ((answer (neoment-moderation--read-from prompt candidates)))
                (cond
                 (answer (funcall on-pick answer))
                 (on-blank (funcall on-blank)))))))))))))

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
With USER-ID nil, read it with `completing-read'.  A read answer that
is not a user id, such as a name or a partial id, is searched in the
user directory (see `neoment-moderation-search-user'), leaving out the
joined members of ROOM-ID, and the user picked is invited with the
same checks.  A USER-ID given is never searched."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p (neoment-room-can-invite-p room))
      (let* ((user (or user-id (neoment-moderation--read-user room-id)))
             (room-name (neoment-moderation--room-name room-id))
             (term (and user (not user-id)
                        (not (neoment-moderation--user-id-p user))
                        (neoment-moderation--search-term user))))
        (cond
         ((null user) nil)
         (term
          (neoment-moderation-search-user
           term "Invite user"
           (lambda (id) (neoment-room-is-member-p room-id id))
           (lambda (id) (neoment-moderation-invite room-id id))))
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

;;;; Reports

(defun neoment-moderation--read-report-reason (target &optional required)
  "Read the reason of a report, prompting `Reason for reporting TARGET: '.
With REQUIRED, ask again while the answer is blank, the prompt then
starting by saying that a reason is required.  `C-g' quits as usual."
  (let* ((prompt (format "Reason for reporting %s: " target))
         (reason (read-string prompt)))
    (while (and required (string-blank-p reason))
      (setq reason (read-string (concat "A reason is required. " prompt))))
    reason))

(defun neoment-moderation--report-result (result kind what)
  "Show the RESULT of a report of KIND about WHAT.
KIND is `event', `room' or `user'; WHAT names the reported thing, such
as \"the message\", the room name or the member label."
  (if-let* ((err (plist-get result :error)))
      (let ((errcode (plist-get err :errcode))
            (status (plist-get err :status)))
        (neoment-notify--error
         (cond
          ((and (memq kind '(room user))
                (or (equal errcode "M_UNRECOGNIZED")
                    (and (null errcode) (memql status '(404 405)))))
           (format "Your homeserver does not support reporting %s"
                   (if (eq kind 'room) "rooms" "users")))
          ((and (eq kind 'event) (equal errcode "M_NOT_FOUND"))
           "The server could not find this message")
          (t (format "Failed to report %s: %s"
                     what (neoment-http-error-message err))))))
    (neoment-notify--message
     (format "Reported %s to your homeserver admins" what))))

(defun neoment-moderation-report-room (room-id)
  "Report the joined room ROOM-ID to the homeserver admins.
Ask for a confirmation and a reason, which is required.  No power
level is needed."
  (when (neoment-moderation--ensure-joined room-id)
    (let ((room-name (neoment-moderation--room-name room-id)))
      (when (y-or-n-p (format "Report %s to your homeserver admins? " room-name))
        (let ((reason (neoment-moderation--read-report-reason room-name t)))
          (neoment-api-report-room
           room-id reason
           (lambda (result)
             (neoment-moderation--report-result result 'room room-name))))))))

(defun neoment-moderation-report-user (room-id &optional user-id)
  "Report USER-ID, seen in the joined room ROOM-ID, to the homeserver admins.
With USER-ID nil, read a member of ROOM-ID with `completing-read'.
Ask for a confirmation and a reason, which is required.  The user's
own account is refused.  No power level is needed."
  (when (neoment-moderation--ensure-joined room-id)
    (when-let* ((user (neoment-moderation--target room-id user-id "Report member: ")))
      (if (equal user (neoment-user-id))
          (neoment-notify--error "You cannot report yourself")
        (let ((label (neoment-moderation--member-label room-id user)))
          (when (y-or-n-p (format "Report %s to your homeserver admins? " label))
            (let ((reason (neoment-moderation--read-report-reason label t)))
              (neoment-api-report-user
               user reason
               (lambda (result)
                 (neoment-moderation--report-result result 'user label))))))))))

;;;; Ignored users

(defvar neoment-moderation--ignore-in-flight nil
  "Non-nil while an ignored users list change is being sent.")

(defun neoment-moderation--clear-ignore-in-flight ()
  "Forget the ignored users list change in flight."
  (setq neoment-moderation--ignore-in-flight nil))

(add-hook 'neoment-client-reset-hook #'neoment-moderation--clear-ignore-in-flight)

(defun neoment-moderation--ignore-busy-p ()
  "Return non-nil, after saying so, when an ignore change is in flight."
  (when neoment-moderation--ignore-in-flight
    (neoment-notify--error "An ignore change is still being sent")
    t))

(defun neoment-moderation--with-ignored-known (callback on-error)
  "Call CALLBACK with no argument once the ignored users list is known.
A known list calls CALLBACK at once.  An unknown list is fetched from
the server first and recorded; on failure ON-ERROR is called with the
error instead.  Nothing is called when the session changed meanwhile."
  (if (neoment-ignored-users-known-p)
      (funcall callback)
    (let ((client neoment--client))
      (neoment-api-get-account-data
       "m.ignored_user_list"
       (lambda (result)
         (when (eq client neoment--client)
           (if-let* ((err (plist-get result :error)))
               (funcall on-error err)
             (unless (neoment-ignored-users-known-p)
               (neoment-client-set-ignored-users
                (neoment-ignored-users-from-content (plist-get result :ok))))
             (funcall callback))))))))

(defun neoment-moderation--write-ignored (user-id add label)
  "Send the ignored users list with USER-ID added (ADD) or removed.
The whole `ignored_users' object is built from the ignored list as it
is now; an unknown list is fetched first.  The list changes only when
the server accepts it; LABEL names USER-ID in the messages.  Nothing
is sent while another change is in flight."
  (unless (neoment-moderation--ignore-busy-p)
    (let ((client neoment--client)
          (verb (if add "ignore" "unignore")))
      (cl-labels ((fail (err)
                    (setq neoment-moderation--ignore-in-flight nil)
                    (neoment-notify--error
                     (format "Failed to %s %s: %s" verb label
                             (neoment-http-error-message err))))
                  (put ()
                    (let* ((current (neoment-ignored-users))
                           (ids (if add
                                    (append (remove user-id current) (list user-id))
                                  (remove user-id current))))
                      (neoment-api-set-account-data
                       "m.ignored_user_list"
                       `((ignored_users . ,(mapcar #'list ids)))
                       (lambda (result)
                         (when (eq client neoment--client)
                           (if-let* ((err (plist-get result :error)))
                               (fail err)
                             (setq neoment-moderation--ignore-in-flight nil)
                             (neoment-client-set-ignored-users ids)
                             (neoment-notify--message
                              (format "%s %s" (if add "Ignored" "Unignored") label)))))))))
        (setq neoment-moderation--ignore-in-flight t)
        ;; Writing from an unknown list would drop the server's list,
        ;; so it is fetched first.
        (neoment-moderation--with-ignored-known #'put #'fail)))))

(defun neoment-moderation--ignore-candidates (room-id)
  "Return the users offered to ignore in ROOM-ID as ((ID . NAME) ...).
They are the joined members of ROOM-ID, when it is a joined room,
except the user and the users already ignored."
  (seq-remove (lambda (candidate) (neoment-user-ignored-p (car candidate)))
              (neoment-moderation--member-candidates room-id)))

(defun neoment-moderation--ignore-question (label)
  "Return the confirmation asked before ignoring the user named LABEL."
  (concat (format "Ignore %s?" label)
          " Their messages and invites will be hidden in every room. "))

(defun neoment-moderation-ignore-user (room-id &optional user-id)
  "Ignore USER-ID, after a confirmation, in every room.
With USER-ID nil, read it with `completing-read', offering the joined
members of ROOM-ID (when it is a joined room) and accepting any typed
id.  ROOM-ID may be nil, when only a typed id is read.  The user's own
id and users already ignored are refused.  No power level is needed."
  (unless (neoment-moderation--ignore-busy-p)
    (when-let* ((user (or user-id
                          (neoment-moderation--read-from
                           "Ignore user: "
                           (neoment-moderation--ignore-candidates room-id)))))
      (cond
       ((not (neoment-moderation--user-id-p user))
        (neoment-notify--error (format "Not a user id: %s" user)))
       ((equal user (neoment-user-id))
        (neoment-notify--error "You cannot ignore yourself"))
       (t
        (let ((label (neoment-moderation--member-label room-id user)))
          (cond
           ((neoment-user-ignored-p user)
            (neoment-notify--error (format "%s is already ignored" label)))
           ((yes-or-no-p (neoment-moderation--ignore-question label))
            (neoment-moderation--write-ignored user t label)))))))))

;;;###autoload
(defun neoment-ignore-user ()
  "Ignore a user, typed as @user:server, after a confirmation.
Works from any buffer: no room is needed.  See
`neoment-moderation-ignore-user'."
  (interactive)
  (if (not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in")
    (neoment-moderation-ignore-user nil)))

(defun neoment-moderation-unignore-user (&optional user-id)
  "Stop ignoring USER-ID.
With USER-ID nil, read one of the ignored users with `completing-read'.
When the ignored users list is not known yet, it is fetched first, and
the question waits for it."
  (cond
   ((neoment-moderation--ignore-busy-p) nil)
   ((not (neoment-logged-in-p))
    (neoment-notify--error "Not logged in"))
   ((not (neoment-ignored-users-known-p))
    (neoment-moderation--with-ignored-known
     (lambda ()
       (neoment-moderation--prompt-later
        (lambda () (neoment-moderation-unignore-user user-id))))
     (lambda (err)
       (neoment-notify--error
        (format "Failed to load the ignored users: %s"
                (neoment-http-error-message err))))))
   ((and (null user-id) (null (neoment-ignored-users)))
    (neoment-notify--message "You are not ignoring anyone"))
   (t
    (when-let* ((user (or user-id
                          (neoment-moderation--read-from
                           "Unignore user: "
                           (neoment-moderation--named
                            (neoment-moderation--in-room nil (neoment-ignored-users)))
                           t))))
      (let ((label (neoment-member-label user nil)))
        (if (neoment-user-ignored-p user)
            (neoment-moderation--write-ignored user nil label)
          (neoment-notify--error (format "%s is not ignored" label))))))))

;;;###autoload
(defun neoment-unignore-user ()
  "Stop ignoring one of the ignored users, read with `completing-read'.
Works from any buffer."
  (interactive)
  (neoment-moderation-unignore-user))

;;;; Power levels

(defun neoment-moderation--level-choices (default)
  "Return the power level choices, DEFAULT being the room's `users_default'.
The result is an alist (LABEL . LEVEL), LEVEL being `custom' for
`Custom...'."
  `(("Admin (100)" . 100)
    ("Moderator (50)" . 50)
    (,(format "Default (%d)" default) . ,default)
    ("Custom..." . custom)))

(defun neoment-moderation--level-default (current default)
  "Return the choice offered as default for a level now at CURRENT.
It is the label of the choice whose level is CURRENT, else `Custom...'.
DEFAULT is the room's `users_default'."
  (or (car (rassoc current (neoment-moderation--level-choices default)))
      "Custom..."))

(defun neoment-moderation--read-level (prompt custom-prompt current default)
  "Read a power level with PROMPT, the level now being CURRENT.
The choices are `Admin (100)', `Moderator (50)', `Default (DEFAULT)'
and `Custom...', DEFAULT being the room's `users_default'.  The
default choice is the one whose level is CURRENT, else `Custom...'.
`Custom...' reads an integer with CUSTOM-PROMPT, CURRENT as default.
Return an integer, or nil."
  (let* ((choices (neoment-moderation--level-choices default))
         (def (neoment-moderation--level-default current default))
         (choice (completing-read prompt (mapcar #'car choices) nil t nil nil def))
         (level (cdr (assoc choice choices))))
    (if (eq level 'custom)
        (let ((n (read-number custom-prompt (and (numberp current) current))))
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
             (level (neoment-moderation--read-level
                     (format "Power level for %s (now %d): " label current)
                     "Power level: " current default)))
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
                   (neoment-client-mark-room-changed room-id)
                   (when (fboundp 'neoment-room-info-refresh)
                     (neoment-room-info-refresh room-id)))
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

;;;; Power levels fetch

(defun neoment-moderation-fetch-power-levels (room-id &optional callback)
  "Fetch the power levels of the joined room ROOM-ID when they are unknown.
A `404' records empty power levels, whose `:state-default' is 0, as the
room has no power-levels event; other errors leave them unknown,
silently.  An answer arriving after a sync already set them is
dropped.  Once the power levels are recorded, the room info buffer of
ROOM-ID re-renders and CALLBACK, when non-nil, is called with no
argument."
  (let ((room (neoment-has-room room-id)))
    (when (and room (null (neoment-room-power-levels room)))
      (neoment-api-request
       'get (neoment-api-room-path room-id "state" "m.room.power_levels" "")
       :callback
       (lambda (result)
         (let ((room (neoment-has-room room-id))
               (err (plist-get result :error)))
           (when (and room (null (neoment-room-power-levels room))
                      (or (not err) (eql (plist-get err :status) 404)))
             (setf (neoment-room-power-levels room)
                   (if err
                       ;; No power-levels event: state events need 0.
                       (plist-put (neoment-power-levels-from-content nil)
                                  :state-default 0)
                     (neoment-power-levels-from-content (plist-get result :ok))))
             (when (fboundp 'neoment-room-info-refresh)
               (neoment-room-info-refresh room-id))
             (when callback (funcall callback)))))))))

;;;; Permissions

(defconst neoment-moderation-permissions
  '((:label "Default level for members" :key (top users_default))
    (:label "Send messages" :key messages)
    (:label "Invite users" :key (top invite))
    (:label "Kick users" :key (top kick))
    (:label "Ban users" :key (top ban))
    (:label "Remove others' messages" :key (top redact))
    (:label "Notify everyone (@room)" :key (notifications "room"))
    (:label "Change the name" :key (event "m.room.name"))
    (:label "Change the topic" :key (event "m.room.topic"))
    (:label "Change the avatar" :key (event "m.room.avatar"))
    (:label "Change who can join" :key (event "m.room.join_rules"))
    (:label "Change history visibility" :key (event "m.room.history_visibility"))
    (:label "Change guest access" :key (event "m.room.guest_access"))
    (:label "Change addresses" :key (event "m.room.canonical_alias"))
    (:label "Change other settings" :key (top state_default))
    (:label "Change permissions" :key (event "m.room.power_levels")))
  "The permissions of a room, in display order.
Each is a plist (:label LABEL :key KEY).  KEY is the power-levels key
the permission edits: (top SYMBOL) for a top-level key, (event TYPE)
for the `events' entry of the state event TYPE, (notifications KEY)
for a `notifications' entry, or `messages' for the level needed to send
messages (see `neoment-moderation--permission-target').")

(defun neoment-moderation--permission (label)
  "Return the permission whose label is LABEL, or nil."
  (seq-find (lambda (permission) (equal (plist-get permission :label) label))
            neoment-moderation-permissions))

(defun neoment-moderation-level-label (level users-default)
  "Return the label of the power LEVEL.
It is `Creator' for the symbol `creator', `Admin (100)' for 100,
`Moderator (50)' for 50, `Default (N)' when LEVEL equals USERS-DEFAULT
\(0 when nil), else `Custom (N)'."
  (cond
   ((eq level 'creator) "Creator")
   ((eql level 100) "Admin (100)")
   ((eql level 50) "Moderator (50)")
   ((eql level (or users-default 0)) (format "Default (%d)" level))
   (t (format "Custom (%d)" level))))

(defconst neoment-moderation--top-level-keys
  '((users_default :users-default 0)
    (events_default :events-default 0)
    (state_default :state-default 50)
    (invite :invite 0)
    (kick :kick 50)
    (ban :ban 50)
    (redact :redact 50))
  "Top-level power-levels keys: (KEY PLIST-KEY DEFAULT).
PLIST-KEY is the key of the parsed power levels, see
`neoment-power-levels-from-content'; DEFAULT the Matrix default.")

(defun neoment-moderation--permission-level (permission levels)
  "Return the level PERMISSION requires under the parsed power LEVELS.
An absent key gives its Matrix default; an absent `events' entry gives
the `state_default' level."
  (pcase (plist-get permission :key)
    ('messages (neoment--levels-event-level levels "m.room.message"))
    (`(top ,key)
     (pcase-let ((`(,plist-key ,default)
                  (alist-get key neoment-moderation--top-level-keys)))
       (or (plist-get levels plist-key) default)))
    (`(event ,type) (neoment--levels-state-level levels type))
    (`(notifications ,key)
     (or (neoment--levels-notification-level levels key) 50))))

(defun neoment-moderation--permission-target (permission content)
  "Return the power-levels key PERMISSION edits in CONTENT.
CONTENT is the parsed `m.room.power_levels' content.  The `messages'
key of `Send messages' resolves to (event \"m.room.message\") when the
`events' of CONTENT have that entry, else to (top events_default).
Other keys are returned as they are."
  (let ((key (plist-get permission :key)))
    (if (eq key 'messages)
        (let ((events (alist-get 'events content)))
          (if (and (consp events) (assq 'm.room.message events))
              '(event "m.room.message")
            '(top events_default)))
      key)))

(defun neoment-moderation--alist-with (alist key value)
  "Return a copy of ALIST with KEY set to VALUE.
An existing entry keeps its place; a new one goes at the end."
  (let ((alist (copy-alist (and (consp alist) alist))))
    (if (assq key alist)
        (progn (setcdr (assq key alist) value) alist)
      (append alist (list (cons key value))))))

(defun neoment-moderation--content-with-permission (content target level)
  "Return a copy of the power levels CONTENT with TARGET set to LEVEL.
TARGET is a key from `neoment-moderation--permission-target'.  Every
other key is kept as it was, in its place; a new key goes at the end."
  (pcase target
    (`(top ,key) (neoment-moderation--alist-with content key level))
    (`(,(and object (or 'event 'notifications)) ,name)
     (let ((field (if (eq object 'event) 'events 'notifications)))
       (neoment-moderation--alist-with
        content field
        (neoment-moderation--alist-with (alist-get field content)
                                        (intern name) level))))))

(defun neoment-moderation--permission-table (levels)
  "Return a completion table over the permission labels.
The candidates keep their list order and are annotated with their
current level label under the parsed power LEVELS, when known."
  (let ((labels (mapcar (lambda (permission) (plist-get permission :label))
                        neoment-moderation-permissions))
        (annotate
         (lambda (label)
           (let ((permission (neoment-moderation--permission label)))
             (if (and levels permission)
                 (concat "  " (neoment-moderation-level-label
                               (neoment-moderation--permission-level permission levels)
                               (plist-get levels :users-default)))
               "")))))
    (lambda (string pred action)
      (if (eq action 'metadata)
          `(metadata (display-sort-function . identity)
                     (cycle-sort-function . identity)
                     (annotation-function . ,annotate))
        (complete-with-action action labels string pred)))))

(defun neoment-moderation--permissions-warning (old new room-name)
  "Return the question to ask before sending NEW, or nil.
OLD and NEW are the `m.room.power_levels' contents before and after
the change, in the room named ROOM-NAME.  The question is asked when
`users_default' newly reaches the level that changing permissions
requires, which lets every member change them, or when that level
drops, whichever key gives it."
  (let* ((old-levels (neoment-power-levels-from-content old))
         (new-levels (neoment-power-levels-from-content new))
         (old-level (neoment--levels-state-level old-levels "m.room.power_levels"))
         (new-level (neoment--levels-state-level new-levels "m.room.power_levels"))
         (old-default (or (plist-get old-levels :users-default) 0))
         (new-default (or (plist-get new-levels :users-default) 0)))
    (cond
     ((and (>= new-default new-level) (< old-default old-level))
      (format "Let every member change every permission in %s? " room-name))
     ((< new-level old-level)
      (format "Let members at level %d change every permission in %s? "
              new-level room-name)))))

(defun neoment-moderation--send-required-level (room-id permission new level done)
  "Send the power levels content NEW, PERMISSION set to LEVEL, in ROOM-ID.
On success, update the room's power levels, re-render its room info
buffer and show the message DONE returns, called with LEVEL and the
new `users_default'."
  (neoment-api-send-state
   room-id "m.room.power_levels" "" new
   (lambda (result)
     (if-let* ((err (plist-get result :error)))
         (neoment-moderation--report-error err "change permissions" nil room-id)
       (let ((levels (neoment-power-levels-from-content new)))
         (when-let* ((room (neoment-has-room room-id)))
           (setf (neoment-room-power-levels room) levels)
           (neoment-client-mark-room-changed room-id)
           (when (fboundp 'neoment-room-info-refresh)
             (neoment-room-info-refresh room-id)))
         (neoment-notify--message
          (if done
              (funcall done level (plist-get levels :users-default))
            (format "%s now needs %s in %s"
                    (plist-get permission :label)
                    (neoment-moderation-level-label
                     level (plist-get levels :users-default))
                    (neoment-moderation--room-name room-id)))))))))

(defun neoment-moderation--apply-required-level (room room-id permission content choose done)
  "Choose and send the level PERMISSION requires in ROOM.
ROOM-ID is the id of ROOM, CONTENT the `m.room.power_levels' content
fetched from the server.  See `neoment-moderation--change-required-level'
for CHOOSE and DONE."
  (let* ((levels (neoment-power-levels-from-content content))
         (default (or (plist-get levels :users-default) 0))
         (label (plist-get permission :label))
         (target (neoment-moderation--permission-target permission content))
         (current (neoment-moderation--permission-level permission levels)))
    (when (neoment-moderation--allowed-p
           (neoment-room-can-set-required-level-p room current nil levels))
      (let ((level (funcall choose current default)))
        (cond
         ((null level) nil)
         ((= level current)
          (neoment-notify--message
           (format "%s already needs %s" label
                   (neoment-moderation-level-label current default))))
         ((not (neoment-moderation--allowed-p
                (neoment-room-can-set-required-level-p room current level levels)))
          nil)
         (t
          (let* ((new (neoment-moderation--content-with-permission
                       content target level))
                 (question (neoment-moderation--permissions-warning
                            content new (neoment-moderation--room-name room-id))))
            (when (or (null question) (yes-or-no-p question))
              (neoment-moderation--send-required-level
               room-id permission new level done)))))))))

(defun neoment-moderation--change-required-level (room-id permission choose done)
  "Change the level PERMISSION requires in the joined room ROOM-ID.
PERMISSION is an entry of `neoment-moderation-permissions'.  The
current power levels content is fetched first; the checks use it, and
only the permission's key changes in the content sent back.  CHOOSE is
called from the command loop with the current level and the room's
`users_default' (0 when absent), and returns the new level or nil to
cancel.  DONE, when non-nil, is called on success with the new level
and `users_default', and returns the message to show."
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
        (err (neoment-moderation--report-error err "change permissions" nil room-id))
        (t
         (let ((content (plist-get result :ok)))
           (neoment-moderation--prompt-later
            (lambda ()
              (when-let* ((room (neoment-has-room room-id)))
                (neoment-moderation--apply-required-level
                 room room-id permission (and (consp content) content)
                 choose done)))))))))))

(defun neoment-moderation--required-level-room (room-id)
  "Return the joined room ROOM-ID when the user may change its permissions.
Otherwise show why and return nil."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (and (neoment-moderation--allowed-p
          (neoment-room-can-set-required-level-p room nil nil))
         room)))

(defun neoment-moderation-set-required-level (room-id &optional permission)
  "Change the level a permission requires in the joined room ROOM-ID.
PERMISSION is the label of an entry of `neoment-moderation-permissions';
when nil, it is read with `completing-read', each candidate annotated
with its current level.  The new level is read with `completing-read',
the current one as default."
  (when-let* ((room (neoment-moderation--required-level-room room-id)))
    (let* ((label (or permission
                      (completing-read
                       "Change permission: "
                       (neoment-moderation--permission-table
                        (neoment-room-power-levels room))
                       nil t)))
           (permission (neoment-moderation--permission label)))
      (if (null permission)
          (neoment-notify--error (format "Unknown permission: %s" label))
        (neoment-moderation--change-required-level
         room-id permission
         (lambda (current default)
           (neoment-moderation--read-level
            (format-prompt (format "Required level for %s" label)
                           (neoment-moderation--level-default current default))
            "Level: " current default))
         nil)))))

(defun neoment-moderation-toggle-read-only (room-id)
  "Toggle whether only moderators can send messages in ROOM-ID.
When `Send messages' requires at most `users_default', it is set to 50;
otherwise back to `users_default'.  When `users_default' is already 50
or more, setting 50 would restrict nobody, so nothing is sent."
  (when (neoment-moderation--required-level-room room-id)
    (let ((room-name (neoment-moderation--room-name room-id)))
      (neoment-moderation--change-required-level
       room-id (neoment-moderation--permission "Send messages")
       (lambda (current default)
         (cond
          ((> current default) default)
          ((>= default 50)
           (neoment-notify--error
            (format "Members already have moderator level in %s" room-name))
           nil)
          (t 50)))
       (lambda (level default)
         (if (> level (or default 0))
             (format "%s is now read-only: only moderators can send messages"
                     room-name)
           (format "Everyone can send messages in %s again" room-name)))))))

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

;;;; State choices

;; A room setting held by one state event whose content has one string
;; out of a fixed set of choices, such as the history visibility.  A
;; setting is a plist:
;;
;;   :type        the state event type
;;   :key         the content key holding the value
;;   :default     the value when the event is missing or empty
;;   :choices     the values and their labels, as (VALUE . LABEL), in order
;;   :get         a function of the room returning the value, nil = unknown
;;   :set         a function of the room and the value recording it
;;   :action      the wording of the change, for errors
;;   :read-action the wording of the fetch, for errors
;;   :subject     the name of the setting in messages
;;   :prompt      a function of the room returning the question

(defun neoment-moderation--choice-label (setting value)
  "Return the label of VALUE among the choices of SETTING.
A value without a label is returned as is, and nil gives \"Unknown\"."
  (cond ((null value) "Unknown")
        ((cdr (assoc value (plist-get setting :choices))))
        (t value)))

(defun neoment-moderation--fetch-state-choice (room-id setting callback)
  "Fetch the value of SETTING in the joined room ROOM-ID.
On success or a 404, which means the default of SETTING, record the
value in the room unless it became known meanwhile, such as from a
sync, and re-render the room's open room info buffer.  Then call
CALLBACK with the result plist of the request; on any other error
nothing is recorded."
  (neoment-api-request
   'get (neoment-api-room-path room-id "state" (plist-get setting :type) "")
   :callback
   (lambda (result)
     (let ((err (plist-get result :error))
           (room (neoment-has-room room-id)))
       (when (and room (null (funcall (plist-get setting :get) room))
                  (or (null err) (eql (plist-get err :status) 404)))
         (let ((content (and (null err) (plist-get result :ok))))
           (funcall (plist-get setting :set) room
                    (or (neoment-events--non-empty-string
                         (and (consp content)
                              (alist-get (plist-get setting :key) content)))
                        (plist-get setting :default)))
           (when (fboundp 'neoment-room-info-refresh)
             (neoment-room-info-refresh room-id))))
       (funcall callback result)))))

(defun neoment-moderation--choice-table (choices)
  "Return a completion table of the labels of CHOICES.
CHOICES is a list of (VALUE . LABEL).  The table's metadata keeps the
labels in their defined order."
  (let ((labels (mapcar #'cdr choices)))
    (lambda (string pred action)
      (if (eq action 'metadata)
          '(metadata (display-sort-function . identity)
                     (cycle-sort-function . identity))
        (complete-with-action action labels string pred)))))

(defun neoment-moderation--read-state-choice (room-id setting)
  "Read and send a new value of SETTING for the joined room ROOM-ID.
The current value's label is the default; picking it, or an empty
answer with no default, sends nothing and says so."
  (when-let* ((room (neoment-has-room room-id)))
    (let* ((choices (plist-get setting :choices))
           (subject (plist-get setting :subject))
           (current (funcall (plist-get setting :get) room))
           (default (cdr (assoc current choices)))
           (label (completing-read
                   (format-prompt (funcall (plist-get setting :prompt) room) default)
                   (neoment-moderation--choice-table choices)
                   nil t nil nil default))
           (value (car (rassoc label choices))))
      (if (or (null value) (equal value current))
          (neoment-notify--message
           (format "%s unchanged: %s" subject
                   (neoment-moderation--choice-label setting current)))
        (neoment-api-send-state
         room-id (plist-get setting :type) ""
         `((,(plist-get setting :key) . ,value))
         (lambda (result)
           (if-let* ((err (plist-get result :error)))
               (neoment-moderation--report-error
                err (plist-get setting :action) nil room-id)
             (when-let* ((room (neoment-has-room room-id)))
               (funcall (plist-get setting :set) room value))
             (neoment-client-mark-room-changed room-id)
             (when (fboundp 'neoment-room-info-refresh)
               (neoment-room-info-refresh room-id))
             (neoment-notify--message
              (format "%s changed: %s" subject label)))))))))

(defun neoment-moderation--set-state-choice (room-id setting)
  "Change the value of SETTING in the joined room ROOM-ID.
Check the user's power level first.  When the current value is not
known it is fetched, and the choice is read once it arrives."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p
           (neoment-moderation--state-check room (plist-get setting :type)
                                            (plist-get setting :action)))
      (if (funcall (plist-get setting :get) room)
          (neoment-moderation--read-state-choice room-id setting)
        (neoment-moderation--fetch-state-choice
         room-id setting
         (lambda (result)
           (let ((err (plist-get result :error)))
             (cond
              ((null (neoment-has-room room-id)) nil)
              ((and err (not (eql (plist-get err :status) 404)))
               (neoment-moderation--report-error
                err (plist-get setting :read-action) nil room-id))
              (t
               (neoment-moderation--prompt-later
                (lambda ()
                  (neoment-moderation--read-state-choice room-id setting))))))))))))

;;;; History visibility

(defconst neoment-moderation-history-visibility-choices
  '(("world_readable" . "Anyone, even without joining")
    ("shared" . "Members, all history")
    ("invited" . "Members, since they were invited")
    ("joined" . "Members, since they joined"))
  "History visibility values of a room and their labels, as (VALUE . LABEL).")

(defconst neoment-moderation--history-visibility-setting
  (list :type "m.room.history_visibility" :key 'history_visibility
        :default "shared"
        :choices neoment-moderation-history-visibility-choices
        :get #'neoment-room-history-visibility
        :set (lambda (room value) (setf (neoment-room-history-visibility room) value))
        :action "change the history visibility"
        :read-action "read the history visibility"
        :subject "History visibility"
        :prompt (lambda (_room)
                  "Earlier messages keep their visibility. \
Who can read messages sent from now on?"))
  "The history visibility, see `neoment-moderation--set-state-choice'.")

(defun neoment-moderation-history-visibility-label (value)
  "Return the label of the history visibility VALUE.
A value without a label is returned as is, and nil gives \"Unknown\"."
  (neoment-moderation--choice-label
   neoment-moderation--history-visibility-setting value))

(defun neoment-moderation--fetch-history-visibility (room-id callback)
  "Fetch the history visibility of the joined room ROOM-ID.
A 404 means the default \"shared\".  CALLBACK is called with the
result plist, see `neoment-moderation--fetch-state-choice'."
  (neoment-moderation--fetch-state-choice
   room-id neoment-moderation--history-visibility-setting callback))

(defun neoment-moderation--history-visibility-table ()
  "Return a completion table of the history visibility labels.
Its metadata keeps the labels in their defined order."
  (neoment-moderation--choice-table neoment-moderation-history-visibility-choices))

(defun neoment-moderation-set-history-visibility (room-id)
  "Change who can read the history of the joined room ROOM-ID.
The choice is read with `completing-read' and only applies to messages
sent from now on.  When the current value is not known it is fetched
first, and the choice is read once it arrives."
  (neoment-moderation--set-state-choice
   room-id neoment-moderation--history-visibility-setting))

;;;; Guest access

(defconst neoment-moderation-guest-access-choices
  '(("can_join" . "Allowed")
    ("forbidden" . "Forbidden"))
  "Guest access values of a room and their labels, as (VALUE . LABEL).")

(defun neoment-moderation--join-rule-short-label (join-rules)
  "Return a short label of the join rule of JOIN-RULES.
JOIN-RULES is a plist of `neoment-join-rules-from-content'.  Unlike
`neoment-join-rules-access-label' it has no parentheses and does not
list the allowed spaces; another rule is returned as it is."
  (let ((rule (plist-get join-rules :rule)))
    (pcase rule
      ("public" "Public")
      ("invite" "Invite only")
      ("knock" "Ask to join")
      ("restricted" "Space members")
      ("knock_restricted" "Space members or ask to join")
      (_ (format "%s" rule)))))

(defun neoment-moderation--guest-access-prompt (room)
  "Return the question of the guest access prompt for ROOM.
It names the room's current join rule when its join rules are known."
  (let ((join-rules (neoment-room-join-rules room)))
    (if join-rules
        (format "Guests can join without an invite only while the room is \
public (now: %s). Guest access"
                (neoment-moderation--join-rule-short-label join-rules))
      "Guests can join without an invite only while the room is public. \
Guest access")))

(defconst neoment-moderation--guest-access-setting
  (list :type "m.room.guest_access" :key 'guest_access
        :default "forbidden"
        :choices neoment-moderation-guest-access-choices
        :get #'neoment-room-guest-access
        :set (lambda (room value) (setf (neoment-room-guest-access room) value))
        :action "change guest access"
        :read-action "read guest access"
        :subject "Guest access"
        :prompt #'neoment-moderation--guest-access-prompt)
  "The guest access, see `neoment-moderation--set-state-choice'.")

(defun neoment-moderation-guest-access-label (value)
  "Return the label of the guest access VALUE.
A value without a label is returned as is, and nil gives \"Unknown\"."
  (neoment-moderation--choice-label
   neoment-moderation--guest-access-setting value))

(defun neoment-moderation--fetch-guest-access (room-id callback)
  "Fetch the guest access of the joined room ROOM-ID.
A 404 means the default \"forbidden\".  CALLBACK is called with the
result plist, see `neoment-moderation--fetch-state-choice'."
  (neoment-moderation--fetch-state-choice
   room-id neoment-moderation--guest-access-setting callback))

(defun neoment-moderation-set-guest-access (room-id)
  "Change whether guest accounts may join the joined room ROOM-ID.
Reads `Allowed' or `Forbidden' with `completing-read', the current
value as default.  Guests only get in without an invite while the room
is public, which the prompt says.  When the current value is not known
it is fetched first, and the choice is read once it arrives."
  (neoment-moderation--set-state-choice
   room-id neoment-moderation--guest-access-setting))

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

;;;; Join rules

(defun neoment-moderation-fetch-join-rules (room-id &optional callback)
  "Fetch the join rules of the joined room ROOM-ID, then call CALLBACK.
The `m.room.join_rules' state event is applied like the sync event.  A
`404' means the room has none, which the Matrix authorization rules
take as invite only; other errors leave the join rules as they were.
An answer is dropped when a live event changed the join rules while the
request was in flight, as it is older than that event.  CALLBACK, when
non-nil, is called once with the result, on success and on failure."
  (let* ((room (neoment-has-room room-id))
         (before (and room (neoment-room-join-rules room))))
    (neoment-api-request
     'get (neoment-api-room-path room-id "state" "m.room.join_rules" "")
     :callback
     (lambda (result)
       (let ((room (neoment-has-room room-id))
             (err (plist-get result :error)))
         (when (and room (eq (neoment-room-join-rules room) before))
           (when-let* ((rules (cond
                               ((eql (plist-get err :status) 404)
                                (list :rule "invite" :allow nil))
                               (err nil)
                               (t (neoment-join-rules-from-content
                                   (plist-get result :ok))))))
             (setf (neoment-room-join-rules room) rules))))
       (when callback (funcall callback result))))))

(defun neoment-moderation--fetch-room-version (room-id callback)
  "Fetch the `m.room.create' event of ROOM-ID, then call CALLBACK.
The event is applied with `neoment-events-apply-fetched-create' unless
the room version became known meanwhile.  Errors are ignored.  CALLBACK
is called once, with no argument."
  (neoment-api-request
   'get (neoment-api-room-path room-id "state" "m.room.create" "")
   :query '((format . "event"))
   :callback
   (lambda (result)
     (let* ((room (neoment-has-room room-id))
            (data (plist-get result :ok))
            (event (if (assq 'content data) data `((content . ,data)))))
       (when (and room (consp data) (not (neoment-room-room-version room)))
         (let ((changed (neoment-events-apply-fetched-create room event)))
           (when (or (plist-get changed :creators-changed)
                     (plist-get changed :type-changed)
                     (plist-get changed :predecessor-changed))
             (neoment-client-mark-room-changed room-id)))))
     (funcall callback))))

(defconst neoment-moderation--join-rule-choices
  '(("Public (anyone can join)" . "public")
    ("Invite only" . "invite")
    ("Ask to join (knock)" . "knock")
    ("Space members" . "restricted")
    ("Space members or ask to join" . "knock_restricted"))
  "Join rules offered when changing who can join, as (LABEL . RULE).")

(defun neoment-moderation--restricted-rule-p (rule)
  "Return non-nil when the join RULE allows the members of spaces."
  (member rule '("restricted" "knock_restricted")))

(defun neoment-moderation--read-join-rule (room room-id)
  "Read the new join rule of ROOM, whose id is ROOM-ID.
Only the rules its room version supports are offered, the current one
being the default.  Return the rule, or nil after saying the rule is
unchanged when the answer is empty."
  (let* ((version (neoment-room-room-version room))
         (choices (seq-filter (lambda (choice)
                                (neoment-join-rule-supported-p (cdr choice) version))
                              neoment-moderation--join-rule-choices))
         (current (plist-get (neoment-room-join-rules room) :rule))
         (default (car (rassoc current choices)))
         (name (neoment-moderation--room-name room-id))
         (label (completing-read (format "Who can join %s: " name)
                                 (mapcar #'car choices) nil t nil nil default)))
    ;; An empty answer, possible when the current rule is not offered,
    ;; leaves the rule as it is.
    (if (or (null label) (string-empty-p label))
        (progn (neoment-notify--message (format "Who can join %s is unchanged" name))
               nil)
      (cdr (assoc label choices)))))

(defun neoment-moderation--space-label (id)
  "Return the label of the space ID in the space prompt.
It is \"NAME (ID)\", commas in NAME replaced by spaces since they
separate the answers of `completing-read-multiple', and NAME trimmed
since those answers are, or ID alone when the space has no name other
than its id."
  (let ((name (neoment-room-display-name id)))
    (if (equal name id)
        id
      (format "%s (%s)" (string-trim (replace-regexp-in-string "," " " name)) id))))

(defun neoment-moderation--space-candidates (room-id allowed)
  "Return the spaces offered for the join rules of ROOM-ID.
They are the joined spaces other than ROOM-ID, plus the ALLOWED space
ids, as an alist (LABEL . ID) sorted by label."
  (let ((ids (delete-dups
              (append (seq-filter (lambda (id)
                                    (and (not (equal id room-id))
                                         (neoment-room-is-space id)))
                                  (mapcar #'neoment-room-id (neoment-rooms)))
                      allowed))))
    (sort (mapcar (lambda (id) (cons (neoment-moderation--space-label id) id)) ids)
          (lambda (a b) (string-lessp (downcase (car a)) (downcase (car b)))))))

(defun neoment-moderation--read-spaces (room room-id)
  "Read the spaces whose members may join ROOM, whose id is ROOM-ID.
The answer starts as the spaces already allowed, else the parent space
of ROOM.  Return the space ids, or nil after saying why there are none."
  (let* ((allowed (plist-get (neoment-room-join-rules room) :allow))
         (candidates (neoment-moderation--space-candidates room-id allowed))
         (parent (neoment-room-space room-id))
         (initial (or (seq-filter #'identity
                                  (mapcar (lambda (id) (car (rassoc id candidates)))
                                          allowed))
                      (and parent
                           (let ((label (car (rassoc (neoment-room-id parent)
                                                     candidates))))
                             (and label (list label)))))))
    (if (null candidates)
        (progn (neoment-notify--error "You are not in any space") nil)
      (let ((ids (delete-dups
                  (delq nil
                        (mapcar (lambda (label)
                                  (cdr (assoc (string-trim label) candidates)))
                                (completing-read-multiple
                                 "Spaces whose members can join: "
                                 (mapcar #'car candidates) nil t
                                 (and initial (string-join initial ","))))))))
        (or ids
            (progn (neoment-notify--error "Choose at least one space") nil))))))

(defun neoment-moderation--join-rules-content (rule spaces)
  "Return the `m.room.join_rules' content of RULE allowing SPACES.
SPACES, room ids, are sent only for the restricted rules.  The content
is built afresh: only `join_rule' and `allow' are defined."
  (if (neoment-moderation--restricted-rule-p rule)
      `((join_rule . ,rule)
        (allow . ,(vconcat (mapcar (lambda (id)
                                     `((type . "m.room_membership") (room_id . ,id)))
                                   spaces))))
    `((join_rule . ,rule))))

(defun neoment-moderation--offer-publish (room-id)
  "Ask whether to publish ROOM-ID in the room directory, and do it."
  (let ((name (neoment-moderation--room-name room-id)))
    (when (y-or-n-p (format "Publish %s in the room directory of %s? "
                            name (neoment-api-server-name)))
      (neoment-api-set-room-visibility
       room-id "public"
       (lambda (result)
         (if-let* ((err (plist-get result :error)))
             (neoment-moderation--report-error
              err "publish the room in the room directory" nil room-id)
           (when-let* ((room (neoment-has-room room-id)))
             (setf (neoment-room-directory-visibility room) "public"))
           (when (fboundp 'neoment-room-info-refresh)
             (neoment-room-info-refresh room-id))
           (neoment-notify--message
            (format "Published %s in the room directory" name))))))))

(defun neoment-moderation--send-join-rule (room-id rule spaces previous)
  "Make RULE, allowing SPACES, the join rule of ROOM-ID.
PREVIOUS is the rule it replaces.  A room made public from another rule
is offered for the room directory."
  (let ((content (neoment-moderation--join-rules-content rule spaces)))
    (neoment-api-send-state
     room-id "m.room.join_rules" "" content
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (neoment-moderation--report-error err "change who can join" nil room-id)
         (let ((rules (neoment-join-rules-from-content
                       (list (cons 'join_rule rule)
                             (cons 'allow (append (alist-get 'allow content) nil))))))
           (when-let* ((room (neoment-has-room room-id)))
             (setf (neoment-room-join-rules room) rules))
           (neoment-client-mark-room-changed room-id)
           (when (fboundp 'neoment-room-info-refresh)
             (neoment-room-info-refresh room-id))
           (neoment-notify--message
            (format "Changed who can join %s: %s"
                    (neoment-moderation--room-name room-id)
                    (neoment-join-rules-access-label rules)))
           (when (and (equal rule "public") (not (equal previous "public")))
             (neoment-moderation--prompt-later
              (lambda () (neoment-moderation--offer-publish room-id))))))))))

(defun neoment-moderation--change-join-rule (room room-id)
  "Read the new join rule of ROOM, whose id is ROOM-ID, and send it."
  (when-let* ((rule (neoment-moderation--read-join-rule room room-id)))
    (let* ((current (neoment-room-join-rules room))
           (restricted (neoment-moderation--restricted-rule-p rule))
           (spaces (if restricted
                       (neoment-moderation--read-spaces room room-id)
                     t)))
      (cond
       ((null spaces) nil)
       ((and (equal rule (plist-get current :rule))
             (or (not restricted)
                 (equal (sort (copy-sequence spaces) #'string<)
                        (sort (copy-sequence (plist-get current :allow)) #'string<))))
        (neoment-notify--message
         (format "Who can join %s is unchanged" (neoment-moderation--room-name room-id))))
       (t
        (neoment-moderation--send-join-rule
         room-id rule (and restricted spaces) (plist-get current :rule)))))))

(defun neoment-moderation-set-join-rule (room-id)
  "Change who can join the joined room ROOM-ID.
The current join rules, and the room version when unknown, are fetched
first.  When the join rules cannot be fetched and are not known from
sync, the change stops with the error.  Then, from the command loop,
the rule is read with `completing-read' among those the room version
supports, and, for the rules that allow the members of spaces, the
spaces with `completing-read-multiple'.  A room made public is offered
for the room directory of the user's server."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p
           (neoment-moderation--state-check room "m.room.join_rules"
                                            "change who can join"))
      (let* ((pending (if (neoment-room-room-version room) 1 2))
             (failure nil)
             (done (lambda ()
                     (setq pending (1- pending))
                     (when (zerop pending)
                       (if (and failure
                                (not (neoment-room-join-rules
                                      (or (neoment-has-room room-id) room))))
                           (neoment-notify--error
                            (format "Failed to fetch who can join %s: %s"
                                    (neoment-moderation--room-name room-id)
                                    (neoment-http-error-message failure)))
                         (neoment-moderation--prompt-later
                          (lambda ()
                            (when-let* ((room (neoment-has-room room-id)))
                              (neoment-moderation--change-join-rule room room-id)))))))))
        (neoment-moderation-fetch-join-rules
         room-id
         (lambda (result)
           (let ((err (plist-get result :error)))
             (when (and err (not (eql (plist-get err :status) 404)))
               (setq failure err)))
           (funcall done)))
        (unless (neoment-room-room-version room)
          (neoment-moderation--fetch-room-version room-id done))))))

;;;; Addresses

(defun neoment-moderation--addresses-refresh (room-id)
  "Re-render the open room info buffer of ROOM-ID, if any."
  (when (fboundp 'neoment-room-info-refresh)
    (neoment-room-info-refresh room-id)))

(defun neoment-moderation--local-list (room)
  "Return the local addresses of ROOM, or nil when they are unknown."
  (let ((local (neoment-room-local-aliases room)))
    (and (listp local) local)))

(defun neoment-moderation-fetch-local-addresses (room-id &optional callback)
  "Fetch the local addresses of the joined room ROOM-ID, then call CALLBACK.
On success they are recorded, sorted, and the room's open room info
buffer is re-rendered, unless they changed while the request was in
flight.  Errors leave them as they were, silently.  CALLBACK, when
non-nil, is called once with the result, on success and on failure."
  (let* ((room (neoment-has-room room-id))
         (before (and room (neoment-room-local-aliases room))))
    (neoment-api-room-aliases
     room-id
     (lambda (result)
       (let ((room (neoment-has-room room-id))
             (data (plist-get result :ok)))
         (when (and room (null (plist-get result :error))
                    (eq (neoment-room-local-aliases room) before))
           (setf (neoment-room-local-aliases room)
                 (sort (seq-filter #'stringp
                                   (let ((aliases (and (consp data)
                                                       (alist-get 'aliases data))))
                                     (and (proper-list-p aliases) aliases)))
                       #'string<))
           (neoment-moderation--addresses-refresh room-id)))
       (when callback (funcall callback result))))))

(defun neoment-moderation-fetch-canonical-alias (room-id &optional callback)
  "Fetch the published addresses of the joined room ROOM-ID.
The `m.room.canonical_alias' state event is applied like the sync event,
without a timeline message; a `404' records no main address and no
alternatives.  Other errors leave them as they were.  An answer is
dropped when they changed while the request was in flight, as it is
older than that change.  When something is recorded, the room's open
room info buffer is re-rendered.  CALLBACK, when non-nil, is called
once with the result, on success and on failure."
  (let* ((room (neoment-has-room room-id))
         (before (and room (neoment-room-canonical-alias room))))
    (neoment-api-request
     'get (neoment-api-room-path room-id "state" "m.room.canonical_alias" "")
     :callback
     (lambda (result)
       (let ((room (neoment-has-room room-id))
             (err (plist-get result :error)))
         (when (and room (eq (neoment-room-canonical-alias room) before)
                    (or (null err) (eql (plist-get err :status) 404)))
           (neoment-events-set-canonical-alias room (and (null err)
                                                         (plist-get result :ok)))
           (neoment-client-mark-room-changed room-id)
           (neoment-moderation--addresses-refresh room-id)))
       (when callback (funcall callback result))))))

(defun neoment-moderation-fetch-directory-visibility (room-id &optional callback)
  "Fetch whether the joined room ROOM-ID is in the room directory.
The `visibility' of the room in the directory of the user's server is
recorded and the room's open room info buffer re-rendered, unless it
changed while the request was in flight.  Errors leave it as it was,
silently.  CALLBACK, when non-nil, is called once with the result."
  (let* ((room (neoment-has-room room-id))
         (before (and room (neoment-room-directory-visibility room))))
    (neoment-api-room-visibility
     room-id
     (lambda (result)
       (let* ((room (neoment-has-room room-id))
              (data (plist-get result :ok))
              (visibility (and (consp data) (alist-get 'visibility data))))
         (when (and room (null (plist-get result :error))
                    (member visibility '("public" "private"))
                    (eq (neoment-room-directory-visibility room) before))
           (setf (neoment-room-directory-visibility room) visibility)
           (neoment-moderation--addresses-refresh room-id)))
       (when callback (funcall callback result))))))

(defun neoment-moderation--address-p (string)
  "Return non-nil when STRING looks like a room address."
  (and (stringp string) (string-match-p "\\`#[^:]+:.+\\'" string)))

(defun neoment-moderation--published-p (canonical alias)
  "Return non-nil when ALIAS is published in CANONICAL.
CANONICAL is a plist of `neoment-canonical-alias-from-content'."
  (member alias (neoment-canonical-alias-list canonical)))

(defun neoment-moderation--canonical-alias-content (canonical)
  "Return the `m.room.canonical_alias' content of CANONICAL.
CANONICAL is a plist (:alias MAIN :alt ALTS).  The content is built
afresh: `alias' only when MAIN is set, and `alt_aliases' always, as a
vector without duplicates or MAIN."
  (let* ((main (plist-get canonical :alias))
         (alt (delete-dups (remove main (copy-sequence (plist-get canonical :alt))))))
    `(,@(and main `((alias . ,main)))
      (alt_aliases . ,(vconcat alt)))))

(defun neoment-moderation--send-published (room-id canonical)
  "Send CANONICAL as the published addresses of ROOM-ID.
CANONICAL is a plist (:alias MAIN :alt ALTS)."
  (let ((content (neoment-moderation--canonical-alias-content canonical))
        (name (neoment-moderation--room-name room-id)))
    (neoment-api-send-state
     room-id "m.room.canonical_alias" "" content
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (neoment-moderation--report-error
            err "change the published addresses" nil room-id)
         (when-let* ((room (neoment-has-room room-id)))
           (neoment-events-set-canonical-alias room content))
         (neoment-client-mark-room-changed room-id)
         (neoment-moderation--addresses-refresh room-id)
         (neoment-notify--message
          (format "Changed the published addresses of %s" name)))))))

(defun neoment-moderation--edit-published (room-id function)
  "Change the published addresses of the joined room ROOM-ID with FUNCTION.
The user must be allowed to send `m.room.canonical_alias'.  The current
published and local addresses are fetched first, so that a stale value
is never sent back; when the published addresses cannot be fetched, the
change stops with the error.  Then, from the command loop, FUNCTION is
called with the published addresses, a plist (:alias MAIN :alt ALTS),
and the local addresses.  It returns the new plist, which is sent, or
nil to send nothing."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (when (neoment-moderation--allowed-p
           (neoment-moderation--state-check room "m.room.canonical_alias"
                                            "change the published addresses"))
      (let* ((pending 2)
             (failure nil)
             (done
              (lambda ()
                (setq pending (1- pending))
                (when (zerop pending)
                  (if failure
                      (neoment-notify--error
                       (format "Failed to fetch the addresses of %s: %s"
                               (neoment-moderation--room-name room-id)
                               (neoment-http-error-message failure)))
                    (neoment-moderation--prompt-later
                     (lambda ()
                       (when-let* ((room (neoment-has-room room-id)))
                         (let ((new (funcall function
                                             (or (neoment-room-canonical-alias room)
                                                 (list :alias nil :alt nil))
                                             (neoment-moderation--local-list room))))
                           (when new
                             (neoment-moderation--send-published room-id new)))))))))))
        (neoment-moderation-fetch-canonical-alias
         room-id
         (lambda (result)
           (let ((err (plist-get result :error)))
             (when (and err (not (eql (plist-get err :status) 404)))
               (setq failure err)))
           (funcall done)))
        (neoment-moderation-fetch-local-addresses
         room-id (lambda (_result) (funcall done)))))))

(defun neoment-moderation--address-candidates (canonical local)
  "Return the LOCAL and published addresses of CANONICAL, sorted."
  (sort (delete-dups (append (copy-sequence local)
                             (neoment-canonical-alias-list canonical)))
        #'string<))

(defconst neoment-moderation--no-main-address "No main address"
  "Choice of the main address prompt that removes the main address.")

(defun neoment-moderation--read-main-address (room-id canonical local)
  "Read the new main address of ROOM-ID.
CANONICAL is its published addresses and LOCAL its local addresses.
Return the new published addresses, or nil after saying why nothing
changes."
  (let* ((name (neoment-moderation--room-name room-id))
         (main (plist-get canonical :alias))
         (answer (string-trim
                  (completing-read
                   (format "Main address of %s: " name)
                   (append (neoment-moderation--address-candidates canonical local)
                           (and main (list neoment-moderation--no-main-address)))
                   nil nil nil nil main))))
    (cond
     ((equal answer neoment-moderation--no-main-address)
      (list :alias nil :alt (plist-get canonical :alt)))
     ((or (string-empty-p answer) (equal answer main))
      (neoment-notify--message (format "Main address of %s is unchanged" name))
      nil)
     ((not (neoment-moderation--address-p answer))
      (neoment-notify--error (format "Not a room address: %s" answer))
      nil)
     (t (list :alias answer :alt (remove answer (plist-get canonical :alt)))))))

(defun neoment-moderation-set-main-address (room-id &optional alias)
  "Change the main address of the joined room ROOM-ID.
The address is read with `completing-read' among the local and
published addresses, any typed address being accepted, after the
current addresses have been fetched.  With ALIAS, make it the main
address without a prompt.  The previous main address is not kept as an
alternative."
  (neoment-moderation--edit-published
   room-id
   (lambda (canonical local)
     (if (null alias)
         (neoment-moderation--read-main-address room-id canonical local)
       (if (equal alias (plist-get canonical :alias))
           (progn (neoment-notify--message
                   (format "Main address of %s is unchanged"
                           (neoment-moderation--room-name room-id)))
                  nil)
         (list :alias alias :alt (remove alias (plist-get canonical :alt))))))))

(defun neoment-moderation--read-alt-addresses (room-id canonical local)
  "Read the new alternative addresses of ROOM-ID.
CANONICAL is its published addresses and LOCAL its local addresses.
Return the new published addresses, or nil after saying why nothing
changes."
  (let* ((name (neoment-moderation--room-name room-id))
         (main (plist-get canonical :alias))
         (alt (plist-get canonical :alt))
         (answers (delete-dups
                   (seq-remove #'string-empty-p
                               (mapcar #'string-trim
                                       (completing-read-multiple
                                        (format "Alternative addresses of %s: " name)
                                        (remove main (neoment-moderation--address-candidates
                                                      canonical local))
                                        nil nil
                                        (and alt (string-join alt ","))))))))
    (if-let* ((invalid (seq-find (lambda (a) (not (neoment-moderation--address-p a)))
                                 answers)))
        (progn (neoment-notify--error (format "Not a room address: %s" invalid))
               nil)
      (if (equal (sort (copy-sequence answers) #'string<)
                 (sort (copy-sequence alt) #'string<))
          (progn (neoment-notify--message
                  (format "Alternative addresses of %s are unchanged" name))
                 nil)
        (list :alias main :alt answers)))))

(defun neoment-moderation-set-alt-addresses (room-id)
  "Change the alternative addresses of the joined room ROOM-ID.
They are read with `completing-read-multiple' among the local and
published addresses, starting with the current alternatives, after the
current addresses have been fetched.  An empty answer removes them all."
  (neoment-moderation--edit-published
   room-id
   (lambda (canonical local)
     (neoment-moderation--read-alt-addresses room-id canonical local))))

(defun neoment-moderation-publish-address (room-id alias)
  "Publish ALIAS as an alternative address of the joined room ROOM-ID."
  (neoment-moderation--edit-published
   room-id
   (lambda (canonical _local)
     (if (neoment-moderation--published-p canonical alias)
         (progn (neoment-notify--message (format "%s is already published" alias))
                nil)
       (list :alias (plist-get canonical :alias)
             :alt (append (plist-get canonical :alt) (list alias)))))))

(defun neoment-moderation--without-address (canonical alias)
  "Return CANONICAL without ALIAS, as main or alternative address."
  (let ((main (plist-get canonical :alias)))
    (list :alias (and (not (equal main alias)) main)
          :alt (remove alias (plist-get canonical :alt)))))

(defun neoment-moderation-unpublish-address (room-id alias)
  "Stop publishing ALIAS, as main or alternative, in the joined room ROOM-ID."
  (neoment-moderation--edit-published
   room-id
   (lambda (canonical _local)
     (if (not (neoment-moderation--published-p canonical alias))
         (progn (neoment-notify--message (format "%s is not published" alias))
                nil)
       (neoment-moderation--without-address canonical alias)))))

(defun neoment-moderation--offer-publish-address (room-id alias)
  "Ask whether to publish the new address ALIAS of ROOM-ID, and do it.
The published addresses are fetched first, and the question is asked
from what they are then: ALIAS is offered as the main address when the
room has none, else as an alternative, so that an existing main address
is never replaced."
  (neoment-moderation--edit-published
   room-id
   (lambda (canonical _local)
     (let ((name (neoment-moderation--room-name room-id))
           (main (plist-get canonical :alias))
           (alt (plist-get canonical :alt)))
       (cond
        ((neoment-moderation--published-p canonical alias)
         (neoment-notify--message (format "%s is already published" alias))
         nil)
        (main
         (and (y-or-n-p (format "Publish %s as an alternative address of %s? "
                                alias name))
              (list :alias main :alt (append alt (list alias)))))
        (t
         (and (y-or-n-p (format "Make %s the main address of %s? " alias name))
              (list :alias alias :alt alt))))))))

(defun neoment-moderation-add-address (room-id)
  "Add a local address to the joined room ROOM-ID.
The localpart is read, and the address is created on the user's
server.  When the local addresses were unknown, they are fetched
afterwards.  When the user may change the published addresses, they are
fetched and publishing the new address is offered: as the main address
when the room has none, else as an alternative."
  (when (neoment-moderation--ensure-joined room-id)
    (let ((alias (format "#%s:%s" (neoment-read-alias-localpart "New address")
                         (neoment-api-server-name))))
      (neoment-api-create-alias
       alias room-id
       (lambda (result)
         (let ((err (plist-get result :error)))
           (cond
            ((eql (plist-get err :status) 409)
             (neoment-notify--error (format "%s is already taken" alias)))
            (err
             (neoment-moderation--report-error
              err (format "add the address %s" alias) nil room-id))
            (t
             (let ((room (neoment-has-room room-id)))
               (when room
                 (if (listp (neoment-room-local-aliases room))
                     (setf (neoment-room-local-aliases room)
                           (sort (cons alias (remove alias (neoment-room-local-aliases room)))
                                 #'string<))
                   ;; Unknown local addresses: fetch them, the new one included.
                   (neoment-moderation-fetch-local-addresses room-id)))
               (neoment-moderation--addresses-refresh room-id)
               (neoment-notify--message (format "Added %s" alias))
               (when (and room (neoment-room-can-send-state-p
                                room "m.room.canonical_alias"))
                 (neoment-moderation--offer-publish-address room-id alias)))))))))))

(defun neoment-moderation--unpublish-removed (room-id alias)
  "Stop publishing the removed address ALIAS of ROOM-ID, when still published.
The published addresses are fetched first; nothing is sent when the
user may not send `m.room.canonical_alias'."
  (neoment-moderation-fetch-canonical-alias
   room-id
   (lambda (result)
     (when-let* ((room (neoment-has-room room-id)))
       (let ((canonical (neoment-room-canonical-alias room)))
         (when (and (null (plist-get result :error))
                    (neoment-moderation--published-p canonical alias)
                    (neoment-room-can-send-state-p room "m.room.canonical_alias"))
           (neoment-moderation--send-published
            room-id (neoment-moderation--without-address canonical alias))))))))

(defun neoment-moderation--delete-address (room-id alias)
  "Delete the address ALIAS of ROOM-ID, after confirming."
  (when (y-or-n-p (format "Remove the address %s? " alias))
    (neoment-api-delete-alias
     alias
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (neoment-moderation--report-error
            err (format "remove the address %s" alias) nil room-id)
         (when-let* ((room (neoment-has-room room-id)))
           (when (listp (neoment-room-local-aliases room))
             (setf (neoment-room-local-aliases room)
                   (remove alias (neoment-room-local-aliases room)))))
         (neoment-moderation--addresses-refresh room-id)
         (neoment-notify--message (format "Removed %s" alias))
         (neoment-moderation--unpublish-removed room-id alias))))))

(defun neoment-moderation--read-local-address (room-id)
  "Read one of the local addresses of ROOM-ID and delete it."
  (when-let* ((room (neoment-has-room room-id)))
    (let ((local (neoment-moderation--local-list room)))
      (if (null local)
          (neoment-notify--message
           (format "%s has no local addresses" (neoment-moderation--room-name room-id)))
        (let ((alias (completing-read "Remove address: " local nil t)))
          (when (member alias local)
            (neoment-moderation--delete-address room-id alias)))))))

(defun neoment-moderation-remove-address (room-id &optional alias)
  "Remove the address ALIAS of the joined room ROOM-ID, after confirming.
With ALIAS nil, read one of the room's local addresses with
`completing-read', fetching them first when they are unknown.  Once
removed, the address is also unpublished when it still is and the user
may change the published addresses."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (cond
     (alias (neoment-moderation--delete-address room-id alias))
     ((listp (neoment-room-local-aliases room))
      (neoment-moderation--read-local-address room-id))
     (t
      (neoment-moderation-fetch-local-addresses
       room-id
       (lambda (result)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error
              (format "Failed to fetch the addresses of %s: %s"
                      (neoment-moderation--room-name room-id)
                      (neoment-http-error-message err)))
           (neoment-moderation--prompt-later
            (lambda () (neoment-moderation--read-local-address room-id))))))))))

;;;; Room directory

(defun neoment-moderation--set-directory (room-id visibility)
  "Set the room directory VISIBILITY of ROOM-ID and report the result.
VISIBILITY is \"public\" or \"private\"."
  (let* ((name (neoment-moderation--room-name room-id))
         (publish (equal visibility "public")))
    (neoment-api-set-room-visibility
     room-id visibility
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (neoment-moderation--report-error
            err (if publish
                    "publish the room in the room directory"
                  "remove the room from the room directory")
            nil room-id)
         (when-let* ((room (neoment-has-room room-id)))
           (setf (neoment-room-directory-visibility room) visibility))
         (neoment-moderation--addresses-refresh room-id)
         (neoment-notify--message
          (if publish
              (format "Published %s in the room directory" name)
            (format "Removed %s from the room directory" name))))))))

(defun neoment-moderation--ask-directory (room-id)
  "Ask whether to publish ROOM-ID in the room directory or remove it."
  (when-let* ((room (neoment-has-room room-id)))
    (let ((name (neoment-moderation--room-name room-id))
          (server (neoment-api-server-name))
          (rule (plist-get (neoment-room-join-rules room) :rule)))
      (if (equal (neoment-room-directory-visibility room) "public")
          (when (y-or-n-p (format "Remove %s from the room directory of %s? "
                                  name server))
            (neoment-moderation--set-directory room-id "private"))
        (when (y-or-n-p
               (if (and rule (not (equal rule "public")))
                   (format "%s is not public. Publish it in the room directory of %s anyway? "
                           name server)
                 (format "Publish %s in the room directory of %s? " name server)))
          (neoment-moderation--set-directory room-id "public"))))))

(defun neoment-moderation-toggle-directory (room-id)
  "Publish the joined room ROOM-ID in the room directory, or remove it.
Its visibility in the room directory of the user's server is fetched
first, then the question is asked from the command loop."
  (when (neoment-moderation--ensure-joined room-id)
    (neoment-moderation-fetch-directory-visibility
     room-id
     (lambda (result)
       (when (neoment-has-room room-id)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error
              (format "Failed to fetch the directory visibility of %s: %s"
                      (neoment-moderation--room-name room-id)
                      (neoment-http-error-message err)))
           (neoment-moderation--prompt-later
            (lambda () (neoment-moderation--ask-directory room-id)))))))))

;;;; Room upgrade

(defvar neoment-moderation--room-versions nil
  "The room versions of the server, as last read from its capabilities.
A plist as `neoment-room-versions-from-capabilities' returns, with
:available nil when the server lists none, or nil when the capabilities
have not been read in this session.  Room info marks unstable versions
from it.")

(defun neoment-moderation--clear-room-versions ()
  "Forget the room versions read from the server's capabilities."
  (setq neoment-moderation--room-versions nil))

(add-hook 'neoment-client-reset-hook #'neoment-moderation--clear-room-versions)

(defun neoment-moderation--read-room-versions (callback)
  "Read the server's room versions from its capabilities, then call CALLBACK.
CALLBACK receives (:ok VERSIONS), VERSIONS being as
`neoment-room-versions-from-capabilities' returns (nil when the server
lists none), or (:error ERR).  A successful read is recorded in
`neoment-moderation--room-versions'."
  (neoment-api-capabilities
   (lambda (result)
     (if (plist-get result :error)
         (funcall callback result)
       (let ((versions (neoment-room-versions-from-capabilities
                        (plist-get result :ok))))
         (setq neoment-moderation--room-versions
               (or versions (list :default nil :available nil)))
         (funcall callback (list :ok versions)))))))

(defun neoment-moderation-room-version-unstable-p (version)
  "Return non-nil when the server lists the room VERSION as unstable.
It is read from the recorded capabilities; nil when they are not known
or do not list VERSION."
  (and (stringp version)
       (equal (cdr (assoc version (plist-get neoment-moderation--room-versions
                                             :available)))
              "unstable")))

(defun neoment-moderation--may-upgrade-p (room)
  "Return non-nil when the upgrade of the joined ROOM is offered.
It is when ROOM has no tombstone and the user may send the state event
`m.room.tombstone' in it (unknown power levels allow it)."
  (and room
       (not (neoment-room-tombstone room))
       (neoment-room-can-send-state-p room "m.room.tombstone")))

(defun neoment-moderation--upgrade-version-choices (versions current)
  "Return the candidates of the upgrade version prompt, as (LABEL . VERSION).
VERSIONS is as `neoment-room-versions-from-capabilities' returns and
CURRENT the version of the room, or nil.  The default version comes
first, then the numeric versions from the highest down, then the others
by name.  Each label is the version followed by \" (default)\",
\" (unstable)\" and \" (current)\" when they apply."
  (let* ((default (plist-get versions :default))
         (sorted (sort (copy-sequence (plist-get versions :available))
                       (lambda (a b)
                         (let ((na (neoment-room-version-number (car a)))
                               (nb (neoment-room-version-number (car b))))
                           (cond ((and na nb) (> na nb))
                                 (na t)
                                 (nb nil)
                                 (t (string< (car a) (car b))))))))
         (ordered (append (seq-filter (lambda (p) (equal (car p) default)) sorted)
                          (seq-remove (lambda (p) (equal (car p) default)) sorted))))
    (mapcar (lambda (pair)
              (let ((version (car pair)))
                (cons (concat version
                              (if (equal version default) " (default)" "")
                              (if (equal (cdr pair) "unstable") " (unstable)" "")
                              (if (equal version current) " (current)" ""))
                      version)))
            ordered)))

(defun neoment-moderation--send-upgrade (room-id version)
  "Upgrade ROOM-ID to the room VERSION and open the new room."
  (let ((name (neoment-moderation--room-name room-id))
        (is-space (neoment-room-is-space room-id)))
    (neoment-notify--message (format "Upgrading %s..." name))
    (neoment-api-upgrade-room
     room-id version
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (neoment-moderation--report-error err "upgrade the room" nil room-id)
         (neoment-notify--message (format "Upgraded %s to version %s" name version))
         (neoment-rooms-open-room-when-free (plist-get result :ok) is-space name))))))

(defun neoment-moderation--ask-upgrade (room-id versions)
  "Read the new version of ROOM-ID among VERSIONS, confirm, and upgrade.
VERSIONS is as `neoment-room-versions-from-capabilities' returns."
  (when-let* ((room (neoment-has-room room-id)))
    (let* ((name (neoment-moderation--room-name room-id))
           (choices (neoment-moderation--upgrade-version-choices
                     versions (neoment-room-room-version room)))
           (default (car (rassoc (plist-get versions :default) choices)))
           (label (completing-read
                   (format "Upgrade %s to version: " name)
                   (neoment-moderation--choice-table
                    (mapcar (lambda (c) (cons (cdr c) (car c))) choices))
                   nil t nil nil default))
           (version (cdr (assoc label choices))))
      (when (and version
                 (yes-or-no-p
                  (format (concat "Upgrade %s to version %s? The room will be"
                                  " closed and its members will have to join"
                                  " the new room ")
                          name version)))
        (neoment-moderation--send-upgrade room-id version)))))

(defun neoment-moderation-upgrade-room (room-id)
  "Upgrade the joined room ROOM-ID to another room version.
The user must be allowed to send `m.room.tombstone', and the room must
not be upgraded already.  The server's room versions are read from its
capabilities, then, from the command loop, the new version is read with
`completing-read' (the server's default first) and the upgrade
confirmed with `yes-or-no-p'.  On success the replacement room opens."
  (when-let* ((room (neoment-moderation--ensure-joined room-id)))
    (cond
     ((neoment-room-tombstone room)
      (neoment-notify--error "This room has already been upgraded"))
     ((neoment-moderation--allowed-p
       (neoment-moderation--state-check room "m.room.tombstone" "upgrade the room"))
      (neoment-moderation--read-room-versions
       (lambda (result)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error
              (concat "Failed to upgrade the room: " (neoment-http-error-message err)))
           (if-let* ((versions (plist-get result :ok)))
               (neoment-moderation--prompt-later
                (lambda () (neoment-moderation--ask-upgrade room-id versions)))
             (neoment-notify--error
              "The server does not list the room versions it supports")))))))))

(provide 'neoment-moderation)
;;; neoment-moderation.el ends here
