;;; neoment-client.el --- Client state for Neoment  -*- lexical-binding: t; -*-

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

;; The in-memory model: the client, its rooms, invited rooms, messages,
;; display names and presence, plus the rules derived from them.

;;; Code:

(require 'cl-lib)
(require 'ring)
(require 'seq)
(require 'subr-x)
(require 'neoment-config)

(defconst neoment-default-device-id "emacs-matrix-client"
  "Device id of a saved session that has none.")

(defconst neoment-room-recent-event-ids-capacity 256
  "How many recent event ids an untracked room remembers.")

(defun neoment-room--make-recent-event-ids ()
  "Return an empty set of recent event ids.
The set is a cons (TABLE . RING): TABLE maps each id to the event's
`origin_server_ts', or t when unknown, and RING holds the ids in
insertion order, oldest first."
  (cons (make-hash-table :test 'equal)
        (make-ring neoment-room-recent-event-ids-capacity)))

;;;; Structures

(cl-defstruct (neoment-client (:constructor neoment-client--create)
                              (:copier nil))
  "A Matrix client session."
  homeserver
  (device-id neoment-default-device-id)
  user-id access-token refresh-token expires-at
  refresh                               ; plist or nil
  sync-token
  synced-at                             ; `float-time' of the last handled
                                        ; sync response.  In memory only.
  ;; Encryption sections of the sync responses the helper did not store
  ;; yet, oldest first: (SINCE . ARGS), SINCE being the token the
  ;; response was requested with.  Never saved; see `neoment-crypto'.
  crypto-batches
  (rooms (make-hash-table :test 'equal))
  (invited-rooms (make-hash-table :test 'equal))
  (knocked-rooms (make-hash-table :test 'equal)) ; room id -> name
  (display-names (make-hash-table :test 'equal)) ; user -> (NAME . TS), profile only
  (presence (make-hash-table :test 'equal))      ; user -> plist
  desired-presence
  push-rules
  ;; Ignored user ids, sorted, from `m.ignored_user_list'; the symbol
  ;; `unknown' until a list is known, see `neoment-client-set-ignored-users'.
  (ignored-users 'unknown)
  ;; MSC2545 image pack account data: the symbol `unknown' until any of
  ;; it is known, else a plist (:user-emotes C :emote-rooms C) where
  ;; each C is the content of `im.ponies.user_emotes' or
  ;; `im.ponies.emote_rooms', nil for none, or the symbol `unknown'
  ;; for a type not known yet.  See `neoment-client-set-image-pack-data'.
  (user-image-packs 'unknown)
  (space-cache (make-hash-table :test 'equal))
  ;; Room id -> room struct of a room previewed without joining.  Never
  ;; saved and never one of the joined rooms, see `neoment-preview-room-get'.
  (preview-rooms (make-hash-table :test 'equal)))

(cl-defstruct (neoment-segment (:constructor neoment-segment--create)
                               (:copier nil))
  "A detached window of a room's timeline, loaded around one event.
See the `detached' slot of `neoment-room'."
  (ids (make-hash-table :test 'equal))  ; timeline event ids of the window
  back-token                            ; dir=b token, or `end'
  forward-token                         ; dir=f token
  anchor                                ; event id the window was opened at
  origin                                ; message key point was on in the live view
  loading)                              ; `back', `forward' or nil

(cl-defstruct (neoment-room (:constructor neoment-room--create)
                            (:copier nil))
  "A joined room."
  id name aliases (topic "") tombstone
  (members (make-hash-table :test 'equal))
  ;; Users whose membership is `invite' or `ban': user id -> t.  In
  ;; memory only, never written by `neoment-storage'; see
  ;; `neoment-room-set-membership'.
  (invited (make-hash-table :test 'equal))
  (banned (make-hash-table :test 'equal))
  ;; User id -> time in ms (`neoment--now-ms') when a live member event
  ;; last changed the user's membership.  In memory only; see
  ;; `neoment-room-note-live-membership'.
  (membership-times (make-hash-table :test 'equal))
  ;; t once all joined and invited users were fetched in this session, or
  ;; `fetching'; nil again when a sync response left out events.  In
  ;; memory only; see `neoment-encrypt'.
  members-complete
  (member-names (make-hash-table :test 'equal)) ; user -> (NAME . TS), NAME nil = cleared
  (events (make-hash-table :test 'equal))
  (pending-events (make-hash-table :test 'equal))
  undecrypted                           ; event id -> job, see `neoment-decrypt'
  (state-ids (make-hash-table :test 'equal)) ; ids seen only in state blocks
  (messages (make-hash-table :test 'equal))
  prev-batch                            ; nil, a token string, or `end'
  ;; Advanced whenever the history token is reset (see
  ;; `neoment-room-set-tracked'), so a history page requested before
  ;; can be ignored; whoever resets `prev-batch' must advance it.  In
  ;; memory only, never written by `neoment-storage'.
  (history-generation 0)
  ;; Thread history state: root id -> plist (:next TOKEN-or-`end'
  ;; :loading BOOL :root-loading BOOL :unsupported BOOL :failed BOOL).
  ;; A fresh table replaces it whenever `neoment-room-set-tracked'
  ;; untracks the room or tracks an untracked one (not when tracking
  ;; a room already tracked), so a late thread response can tell it
  ;; is stale.  In memory only, never written by `neoment-storage'.
  (thread-batches (make-hash-table :test 'equal))
  ;; Both only while tracked, in memory only, never written by
  ;; `neoment-storage'; see `neoment-gap'.
  gaps                                  ; list of `neoment-gap', oldest first
  timeline-end                          ; id of the newest sync timeline event
  ;; The window the room buffer shows instead of the live timeline: a
  ;; `neoment-segment', or nil for the live timeline.  In memory only,
  ;; never written by `neoment-storage'; cleared whenever
  ;; `neoment-room-set-tracked' changes the tracked state.
  detached
  last-activity                         ; plist (:timestamp :event-id :age)
  unread-activity                       ; plist (:timestamp :event-id :age)
  is-direct is-favorite is-lowpriority
  space-rooms typing fully-read
  ;; (EVENT-ID . TS) of the fully read event, used only while EVENT-ID is
  ;; `fully-read', see `neoment-room-set-fully-read'.
  fully-read-ts
  (unread-notifications 0) (unread-highlights 0)
  joined-member-count unread
  read-receipt                          ; plist (:event-id :ts :event-ts :is-local)
  ;; Latest receipt of every user per thread: thread key ("main" or the
  ;; root id) -> hash of user id -> plist (:event-id :ts :event-ts).
  (receipts (make-hash-table :test 'equal))
  ;; Read marker holds: thread key -> (timestamp . event-id).  For
  ;; "main", the unread-activity timestamp (and event id); for a root
  ;; id, the newest reply's; recorded when `m' is pressed, see
  ;; `neoment-room--read-held-p'.  In memory only, never written by
  ;; `neoment-storage'.
  (read-holds (make-hash-table :test 'equal))
  avatar-url is-tracked
  summary                               ; plist (:heroes :joined :invited)
  (sender-faces (make-hash-table :test 'equal))
  power-levels                          ; nil = unknown, else plist, see
                                        ; `neoment-power-levels-from-content'
                                        ; (`:notifications' included)
  creators                              ; user ids of a version 12+ room
  creators-known                        ; non-nil once `m.room.create' was seen
  room-type                             ; `type' of `m.room.create', e.g. "m.space"
  join-rules                            ; nil = unknown, else plist, see
                                        ; `neoment-join-rules-from-content'
  room-version                          ; nil = unknown, else a string
  history-visibility                    ; nil = unknown, else the string of
                                        ; `m.room.history_visibility'
  canonical-alias                       ; nil = unknown, else plist, see
                                        ; `neoment-canonical-alias-from-content'
  ;; Local addresses (`GET /rooms/{roomId}/aliases'): `:unknown' until
  ;; fetched, else a sorted list of strings.  In memory only.
  (local-aliases :unknown)
  ;; Room directory visibility: nil = unknown, else "public" or
  ;; "private".  In memory only.
  directory-visibility
  guest-access                          ; nil = unknown, else the string of
                                        ; `m.room.guest_access'
  predecessor                           ; nil, else plist, see
                                        ; `neoment-room-predecessor-from-create-event'
  pinned-events                         ; event ids of `m.room.pinned_events',
                                        ; oldest pin first, nil = none
  ;; nil = unknown, `encrypted' or `unencrypted'.  Saved in the cache;
  ;; never goes back from `encrypted', see `neoment-room-set-encryption'.
  encryption
  ;; `float-time' when the server last said that the room is unencrypted,
  ;; or nil.  In memory only.
  encryption-checked-at
  ;; nil = unknown, else the `m.room.encryption' settings of an encrypted
  ;; room, see `neoment-encryption-settings-from-content'.  In memory only.
  encryption-settings
  ;; Which of `settings' (the slot above) and `visibility' (the history
  ;; visibility) may have changed while sync did not work, until a live
  ;; event or a fetch tells.  In memory only; see `neoment-encrypt'.
  stale-facts
  ;; MSC2545 room image packs: an alist (STATE-KEY . (:event-id ID
  ;; :content CONTENT)) of the `im.ponies.room_emotes' state events,
  ;; nil for none, or the symbol `unknown' for a room loaded from an
  ;; older cache.  Saved in the cache; see `neoment-events--set-room-pack'.
  image-packs
  ;; 1:1 calls seen in the timeline: call id -> plist (:caller
  ;; :invite-ts :answer-ts).  Filled only while tracked, cleared when
  ;; untracked.  In memory only, never written by `neoment-storage'.
  (calls (make-hash-table :test 'equal))
  ;; Group call members: state key of an
  ;; `org.matrix.msc3401.call.member' or `m.rtc.member' event -> expiry
  ;; time in ms.  Saved in the cache; see `neoment-room-call-active-p'.
  (call-members (make-hash-table :test 'equal))
  ;; Ids handled while untracked, see `neoment-room-remember-event-id'.
  (recent-event-ids (neoment-room--make-recent-event-ids)))

(cl-defstruct (neoment-invited-room (:constructor neoment-invited-room--create)
                                    (:copier nil))
  "A room the user was invited to."
  id name alias (topic "") members avatar-url
  inviter)                              ; user id who sent the invite, or nil

(cl-defstruct (neoment-message (:constructor neoment-message--create)
                               (:copier copy-neoment-message))
  "A message shown in a room timeline."
  id sender content formatted-content timestamp age
  edit-data                             ; plist (:id :timestamp), and :edit-id on quotes
  original                              ; plist (:content :formatted-content :attachment :mentions :msgtype), not persisted
  edits                                 ; list of (:edit-id :timestamp :new-content),
                                        ; newest first, not persisted
  was-redacted mentions
  replying-to                           ; `neoment-message' or nil
  reactions                             ; alist KEY -> list of (EVENT-ID . SENDER)
  reaction-shortcodes                   ; alist mxc KEY -> SHORTCODE
  attachment                            ; plist
  is-state
  is-sticker                            ; from an `m.sticker' event
  undecryptable                         ; from an `m.room.encrypted' event that
                                        ; is not decrypted: its content is a
                                        ; fixed text
  encrypted                             ; t from an `m.room.encrypted' event,
                                        ; `partly' when only an edit, reaction
                                        ; or vote it shows is from one
  msgtype                               ; msgtype string of the version shown, or nil
  thread-root-id thread-replies-count
  ;; Non-nil while the message was only loaded for a thread (an old root
  ;; or a reply from a thread page), until the room timeline delivers
  ;; it.  Not persisted.
  thread-only
  placeholder
  pinned-id                             ; event id a pin notice refers to, not persisted
  ;; Poll data of a poll start, or nil: a plist
  ;; (:kind disclosed|undisclosed :max-selections N
  ;;  :answers ((ID . TEXT) ...)               ; poll order
  ;;  :responses ((:event-id :sender :ts :selections LIST-or-`invalid') ...)
  ;;  :ends ((:event-id :sender :ts) ...)
  ;;  :relations nil|loading|loaded|partial|failed)
  ;; A record made locally also has `:local' t (see
  ;; `neoment-events--record-poll-relation'); it is never saved.
  ;; `:relations' is the load state of the poll's relations; it is never
  ;; saved.  The tally is computed by `neoment-events-poll-tally'.
  poll)

;;;; The current client

(defvar neoment--client nil
  "The current `neoment-client', or nil.")

(defvar-local neoment--room-id nil
  "Id of the room shown in the current buffer.")

(defvar-local neoment--thread-root-id nil
  "Id of the thread root shown in the current thread buffer.")

(defvar neoment-client-room-changed-functions nil
  "Functions called with a room id when that room changed.")

(defvar neoment-client-room-removed-functions nil
  "Functions called with a room id after that room is removed.
`neoment-remove-room' runs them once the room is forgotten.  An error
in one function is reported with `message' and does not stop the
other functions or the caller.")

(defvar neoment-client-fetch-display-name-function nil
  "Function called with a user id to fetch its display name.")

(defvar neoment-client-reset-hook nil
  "Hook run by `neoment-client-reset' after the new client is installed.
Modules that keep per-account state outside the client clear it here.")

(defvar neoment-client-room-untracked-functions nil
  "Functions called with a room when it stops being tracked.
Modules that keep per-room state outside the room drop it here.")

(defvar neoment-client-messages-removing-functions nil
  "Functions called with a room and the messages about to leave it.
Run before the messages are removed from the room's message table,
while the room still stores them, when the room is tracked or untracked
and when an untracked room replaces its kept message with a newer one.")

(defun neoment--defer (function &rest args)
  "Call FUNCTION with ARGS from the command loop, outside process callbacks."
  (apply #'run-at-time 0 nil function args))

(defun neoment--now-ms ()
  "Return the current time in milliseconds."
  (truncate (* 1000 (float-time))))

(defun neoment-client-new-device-id ()
  "Return a new random device id.
It must be new for each session: other clients refuse new keys of a
device whose keys they already know."
  (let ((chars "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"))
    (apply #'string (append "EMACS" (cl-loop repeat 10 collect
                                             (aref chars (random (length chars))))))))

(defun neoment-client-reset (homeserver)
  "Start a new client for HOMESERVER, keeping only the device id.
Without an earlier client it gets a new device id.
Run `neoment-client-reset-hook' and return the new client."
  (let ((device-id (and neoment--client
                        (neoment-client-device-id neoment--client))))
    (setq neoment--client (neoment-client--create
                           :homeserver homeserver
                           :device-id (or device-id
                                          (neoment-client-new-device-id)))))
  (run-hooks 'neoment-client-reset-hook)
  neoment--client)

(defun neoment-logged-in-p ()
  "Return non-nil when there is an active session."
  (and neoment--client
       (neoment-client-access-token neoment--client)
       (neoment-client-user-id neoment--client)
       t))

(defun neoment-user-id ()
  "Return the current user id, or nil."
  (and neoment--client (neoment-client-user-id neoment--client)))

(defun neoment-client-mark-room-changed (room-id)
  "Signal that the room ROOM-ID changed."
  (run-hook-with-args 'neoment-client-room-changed-functions room-id))

;;;; Rooms

(defun neoment-get-room (room-id)
  "Return the room ROOM-ID, creating it when missing."
  (let ((rooms (neoment-client-rooms neoment--client)))
    (or (gethash room-id rooms)
        (puthash room-id (neoment-room--create :id room-id :name room-id)
                 rooms))))

(defun neoment-has-room (room-id)
  "Return the room ROOM-ID when it is a joined room."
  (and neoment--client
       (gethash room-id (neoment-client-rooms neoment--client))))

(defun neoment-get-invited-room (room-id)
  "Return the invited room ROOM-ID, creating it when missing."
  (let ((rooms (neoment-client-invited-rooms neoment--client)))
    (or (gethash room-id rooms)
        (puthash room-id (neoment-invited-room--create :id room-id
                                                       :name room-id)
                 rooms))))

(defun neoment-has-invited-room (room-id)
  "Return the invited room ROOM-ID, or nil."
  (and neoment--client
       (gethash room-id (neoment-client-invited-rooms neoment--client))))

(defun neoment-preview-room-get (room-id)
  "Return the room struct of ROOM-ID previewed without joining, or nil.
Only the room and member name lookups consult preview rooms; they are
never joined rooms, listed or saved."
  (and neoment--client room-id
       (gethash room-id (neoment-client-preview-rooms neoment--client))))

(defun neoment-client-add-preview-room (room)
  "Register the preview room struct ROOM under its id."
  (puthash (neoment-room-id room) room (neoment-client-preview-rooms neoment--client)))

(defun neoment-client-remove-preview-room (room)
  "Forget the preview room struct ROOM, unless another struct replaced it."
  (when neoment--client
    (let ((rooms (neoment-client-preview-rooms neoment--client)))
      (when (eq (gethash (neoment-room-id room) rooms) room)
        (remhash (neoment-room-id room) rooms)))))

(defun neoment-remove-room (room-id)
  "Forget the joined, invited or knocked room ROOM-ID."
  (remhash room-id (neoment-client-rooms neoment--client))
  (remhash room-id (neoment-client-invited-rooms neoment--client))
  (remhash room-id (neoment-client-knocked-rooms neoment--client))
  (clrhash (neoment-client-space-cache neoment--client))
  (run-hook-wrapped 'neoment-client-room-removed-functions
                    #'neoment-client--run-room-removed room-id))

(defun neoment-client--run-room-removed (function room-id)
  "Call FUNCTION with ROOM-ID, reporting an error instead of signaling it.
Return nil so `run-hook-wrapped' goes on with the next function."
  (condition-case err
      (funcall function room-id)
    (error
     (message "neoment: room removal hook %S failed for %s: %s"
              function room-id (error-message-string err))))
  nil)

(defun neoment-rooms ()
  "Return the list of joined rooms."
  (and neoment--client
       (hash-table-values (neoment-client-rooms neoment--client))))

(defun neoment-invited-rooms ()
  "Return the list of invited rooms."
  (and neoment--client
       (hash-table-values (neoment-client-invited-rooms neoment--client))))

;;;; Ignored users

(defvar neoment-client-ignored-users-changed-functions nil
  "Functions called with the old and new ignored users lists.
Run by `neoment-client-set-ignored-users' when the set changed.")

(defun neoment-ignored-users ()
  "Return the sorted list of ignored user ids, nil when none or unknown."
  (and neoment--client
       (let ((ids (neoment-client-ignored-users neoment--client)))
         (and (listp ids) ids))))

(defun neoment-ignored-users-known-p ()
  "Return non-nil when the ignored users list of the session is known."
  (and neoment--client
       (listp (neoment-client-ignored-users neoment--client))))

(defun neoment-user-ignored-p (user-id)
  "Return non-nil when USER-ID is ignored."
  (and user-id (member user-id (neoment-ignored-users)) t))

(defun neoment-client--ignorable-id-p (id)
  "Return non-nil when ID is a string that looks like a Matrix user id."
  (and (stringp id) (string-match-p "\\`@[^:]+:.+\\'" id)))

(defun neoment-ignored-users-from-content (content)
  "Return the user ids of the parsed `m.ignored_user_list' CONTENT.
They are the keys of its `ignored_users' object; a missing or non-object
`ignored_users' gives nil."
  (let ((users (and (listp content) (alist-get 'ignored_users content))))
    (and (proper-list-p users)
         (seq-every-p (lambda (pair) (and (consp pair) (symbolp (car pair)))) users)
         (mapcar (lambda (pair) (symbol-name (car pair))) users))))

(defun neoment-client-normalize-ignored-users (ids)
  "Return the strings of IDS that look like user ids, sorted, no duplicates."
  (sort (delete-dups (seq-filter #'neoment-client--ignorable-id-p
                                 (and (proper-list-p ids) (copy-sequence ids))))
        #'string<))

(defun neoment-client-set-ignored-users (ids)
  "Set the ignored users of the session to IDS and mark the list known.
Only strings that look like user ids are kept, without duplicates and
sorted.  When the set changed, invited rooms whose inviter is now
ignored are dropped and `neoment-client-ignored-users-changed-functions'
run with the old and new lists.  Going from unknown to an empty list is
no change."
  (let* ((new (neoment-client-normalize-ignored-users ids))
         (old (neoment-ignored-users)))
    (setf (neoment-client-ignored-users neoment--client) new)
    (unless (equal old new)
      (dolist (invited (neoment-invited-rooms))
        (when (member (neoment-invited-room-inviter invited) new)
          (neoment-remove-room (neoment-invited-room-id invited))))
      (run-hook-with-args 'neoment-client-ignored-users-changed-functions old new))))

;;;; Image packs

(defconst neoment-client-image-pack-data-types
  '(("im.ponies.user_emotes" . :user-emotes)
    ("im.ponies.emote_rooms" . :emote-rooms))
  "The MSC2545 global account data types and their keys in the client.")

(defun neoment-client--json-object (value)
  "Return VALUE when it is a parsed non-empty JSON object, else nil."
  (and (consp value) (proper-list-p value)
       (seq-every-p (lambda (pair) (and (consp pair) (symbolp (car pair)))) value)
       value))

(defun neoment-client-image-pack-data (type)
  "Return the stored content of the image pack account data TYPE.
TYPE is `im.ponies.user_emotes' or `im.ponies.emote_rooms'.  Return
nil when it is unknown or empty."
  (let ((data (and neoment--client
                   (neoment-client-user-image-packs neoment--client)))
        (key (alist-get type neoment-client-image-pack-data-types nil nil #'equal)))
    (and (consp data) key
         (let ((content (plist-get data key)))
           (and (listp content) content)))))

(defun neoment-client-image-pack-data-known-p (&optional type)
  "Return non-nil when the image pack account data TYPE is known.
Without TYPE, return non-nil when both types are known."
  (let ((data (and neoment--client
                   (neoment-client-user-image-packs neoment--client))))
    (and (consp data)
         (seq-every-p (lambda (entry)
                        (not (eq (plist-get data (cdr entry)) 'unknown)))
                      (if type
                          (seq-filter (lambda (entry) (equal (car entry) type))
                                      neoment-client-image-pack-data-types)
                        neoment-client-image-pack-data-types)))))

(defun neoment-client-set-image-pack-data (type content)
  "Store CONTENT as the image pack account data TYPE and mark it known.
TYPE is `im.ponies.user_emotes' or `im.ponies.emote_rooms'; any other
TYPE is ignored.  A CONTENT that is not a JSON object counts as empty.
The other type stays as it was, unknown until set."
  (when-let* ((key (alist-get type neoment-client-image-pack-data-types
                              nil nil #'equal)))
    (let ((data (neoment-client-user-image-packs neoment--client)))
      (unless (consp data)
        (setq data (list :user-emotes 'unknown :emote-rooms 'unknown)))
      (setf (neoment-client-user-image-packs neoment--client)
            (plist-put (copy-sequence data) key
                       (neoment-client--json-object content))))))

(defun neoment-room-call-active-p (room &optional now-ms)
  "Return non-nil when ROOM has a group call member that has not expired.
NOW-MS is the time to judge at, in ms (default: `neoment--now-ms').
ROOM's call members are not changed; see
`neoment-room-prune-call-members'."
  (let ((now (or now-ms (neoment--now-ms))))
    (catch 'active
      (maphash (lambda (_key expiry)
                 (when (and (numberp expiry) (> expiry now))
                   (throw 'active t)))
               (neoment-room-call-members room))
      nil)))

(defun neoment-room-prune-call-members (room &optional now-ms)
  "Drop the call members of ROOM that have expired at NOW-MS (ms).
NOW-MS defaults to `neoment--now-ms'."
  (let ((members (neoment-room-call-members room))
        (now (or now-ms (neoment--now-ms)))
        (expired nil))
    (maphash (lambda (key expiry)
               (unless (and (numberp expiry) (> expiry now))
                 (push key expired)))
             members)
    (dolist (key expired)
      (remhash key members))))

(defun neoment-room-image-packs-known-p (room)
  "Return non-nil when the image packs of ROOM are known."
  (not (eq (neoment-room-image-packs room) 'unknown)))

;;;; Knocked rooms

(defun neoment-room-knocked-p (room-id)
  "Return non-nil when the user has knocked on ROOM-ID."
  (and neoment--client
       (gethash room-id (neoment-client-knocked-rooms neoment--client))
       t))

(defun neoment-knocked-room-ids ()
  "Return the ids of the rooms the user has knocked on."
  (and neoment--client
       (hash-table-keys (neoment-client-knocked-rooms neoment--client))))

(defun neoment-knocked-room-name (room-id)
  "Return the name of the knocked room ROOM-ID, or nil."
  (and neoment--client
       (gethash room-id (neoment-client-knocked-rooms neoment--client))))

(defun neoment-client-set-knocked (room-id name)
  "Record ROOM-ID as knocked, with display NAME."
  (when neoment--client
    (puthash room-id (or name room-id)
             (neoment-client-knocked-rooms neoment--client))))

(defun neoment-client-clear-knocked (room-id)
  "Forget the knock on ROOM-ID."
  (when neoment--client
    (remhash room-id (neoment-client-knocked-rooms neoment--client))))

;;;; Messages

(defun neoment-message< (a b)
  "Return non-nil when message A sorts before message B.
Messages sort by timestamp, then by larger age first."
  (let ((ta (or (neoment-message-timestamp a) 0))
        (tb (or (neoment-message-timestamp b) 0)))
    (if (= ta tb)
        (> (or (neoment-message-age a) 0) (or (neoment-message-age b) 0))
      (< ta tb))))

(defun neoment-room-sorted-messages (room)
  "Return the messages of ROOM in timeline order."
  (sort (hash-table-values (neoment-room-messages room)) #'neoment-message<))

(defun neoment-room-last-message (room &optional predicate)
  "Return the newest non-state message of ROOM, or nil.
Thread-only messages are not part of the room timeline, so they never
count.  With PREDICATE, only messages for which it returns non-nil
count."
  (let (best)
    (maphash (lambda (_ m)
               (when (and (not (neoment-message-is-state m))
                          (not (neoment-message-thread-only m))
                          (or (null predicate) (funcall predicate m))
                          (or (null best) (neoment-message< best m)))
                 (setq best m)))
             (neoment-room-messages room))
    best))

(defun neoment-room-get-message (room id)
  "Return the message of ROOM stored under ID, or nil."
  (gethash id (neoment-room-messages room)))

(defun neoment-room-find-message (room id)
  "Return the message of ROOM whose id or original id is ID."
  (or (gethash id (neoment-room-messages room))
      (seq-find (lambda (m) (equal (neoment-message-id m) id))
                (hash-table-values (neoment-room-messages room)))))

(defun neoment-room-replied-message (room message)
  "Return the message of ROOM that MESSAGE replies to, or nil.
That is the message ROOM stores under the quote's id when it is loaded,
else the quote itself."
  (when-let* ((quote (neoment-message-replying-to message)))
    (or (neoment-room-get-message room (neoment-message-id quote))
        quote)))

(defun neoment-room--removing-messages (room messages)
  "Run `neoment-client-messages-removing-functions' for MESSAGES of ROOM."
  (when messages
    (run-hook-with-args 'neoment-client-messages-removing-functions
                        room messages)))

(defun neoment-room-add-message (room message)
  "Add MESSAGE to ROOM.
An untracked room only keeps its newest non-state message."
  (let ((messages (neoment-room-messages room)))
    (cond
     ((neoment-room-is-tracked room)
      (puthash (neoment-message-effective-id message) message messages))
     ((neoment-message-is-state message))
     (t
      (let ((last (neoment-room-last-message room)))
        (when (or (null last) (neoment-message< last message))
          (neoment-room--removing-messages room (hash-table-values messages))
          (clrhash messages)
          (puthash (neoment-message-effective-id message) message messages)))))
    message))

(defun neoment-room-seen-event-id-p (room id)
  "Return non-nil when ROOM remembers the recent event id ID."
  (gethash id (car (neoment-room-recent-event-ids room))))

(defun neoment-room-remember-event-id (room id &optional ts)
  "Remember the event id ID in ROOM, forgetting the oldest id at capacity.
TS is the event's `origin_server_ts'.  When it is a number it is kept
with ID, see `neoment-room-remembered-event-timestamp'."
  (let* ((set (neoment-room-recent-event-ids room))
         (table (car set))
         (order (cdr set))
         (value (if (numberp ts) ts t)))
    (if (gethash id table)
        (when (numberp ts)
          (puthash id value table))
      ;; A full ring overwrites its oldest slot on insert, so only the
      ;; table needs the oldest id removed.
      (when (>= (ring-length order) (ring-size order))
        (remhash (ring-ref order (1- (ring-length order))) table))
      (ring-insert order id)
      (puthash id value table))
    id))

(defun neoment-room-remembered-event-timestamp (room id)
  "Return the timestamp remembered with the recent event id ID in ROOM.
Return nil when ID is not remembered or was remembered without one."
  (let ((value (gethash id (car (neoment-room-recent-event-ids room)))))
    (and (numberp value) value)))

(defun neoment-room-forget-event-ids (room)
  "Forget every recent event id remembered by ROOM."
  (let ((set (neoment-room-recent-event-ids room)))
    (clrhash (car set))
    (let ((order (cdr set)))
      (while (not (ring-empty-p order))
        (ring-remove order)))))

(defun neoment-room--remember-tracked-event-ids (room)
  "Remember the ids of the newest raw events of tracked ROOM.
At most `neoment-room-recent-event-ids-capacity' ids are kept, newest
by `origin_server_ts', with their timestamps, so events seen while
tracked are still ignored when delivered again after the room stops
being tracked, and their timestamps can still be looked up."
  (let ((events nil))
    (maphash (lambda (id event)
               (let ((ts (alist-get 'origin_server_ts event)))
                 (push (list (if (numberp ts) ts 0) id ts) events)))
             (neoment-room-events room))
    (setq events (sort events (lambda (a b) (> (car a) (car b)))))
    (dolist (entry (nreverse (seq-take events neoment-room-recent-event-ids-capacity)))
      (neoment-room-remember-event-id room (nth 1 entry) (nth 2 entry)))))

(defun neoment-room-set-tracked (room tracked)
  "Set whether ROOM is TRACKED (open in a buffer).
Tracking a room that is already tracked changes nothing: its messages,
raw events, thread history, history token and gaps are kept.  Tracking
an untracked room clears its messages (only its last message is kept
while untracked) and its thread history.  Untracking releases all of
its data except its last message."
  (if (and tracked (neoment-room-is-tracked room))
      room
    (neoment-room--set-tracked room tracked)))

(defun neoment-room--set-tracked (room tracked)
  "Set whether ROOM is TRACKED, ROOM changing between the two states.
See `neoment-room-set-tracked'."
  (neoment-room-forget-event-ids room)
  (setf (neoment-room-detached room) nil)
  (if tracked
      (progn
        (neoment-room--removing-messages
         room (hash-table-values (neoment-room-messages room)))
        (clrhash (neoment-room-messages room))
        (setf (neoment-room-thread-batches room) (make-hash-table :test 'equal)))
    (neoment-room--remember-tracked-event-ids room)
    (let ((last (neoment-room-last-message room)))
      (neoment-room--removing-messages
       room (remq last (hash-table-values (neoment-room-messages room))))
      (clrhash (neoment-room-messages room))
      (when last
        (puthash (neoment-message-effective-id last) last
                 (neoment-room-messages room))))
    (setf (neoment-room-thread-batches room) (make-hash-table :test 'equal))
    (clrhash (neoment-room-events room))
    (clrhash (neoment-room-pending-events room))
    (clrhash (neoment-room-state-ids room))
    (setf (neoment-room-prev-batch room) nil
          (neoment-room-gaps room) nil
          (neoment-room-timeline-end room) nil)
    (cl-incf (neoment-room-history-generation room)))
  (setf (neoment-room-is-tracked room) tracked)
  (unless tracked
    (run-hook-with-args 'neoment-client-room-untracked-functions room))
  room)

(defun neoment-message-effective-id (message)
  "Return the id used to reply to or react to MESSAGE."
  (or (plist-get (neoment-message-edit-data message) :id)
      (neoment-message-id message)))

(defun neoment-message-attachment-label (message)
  "Return the text naming the attachment of MESSAGE, or nil without one.
It is the attachment's file name when that is a non-empty string, else
\"Sticker\" for a sticker, else a word for the attachment's type."
  (when-let* ((attachment (neoment-message-attachment message)))
    (let ((filename (plist-get attachment :filename)))
      (cond
       ((and (stringp filename) (not (string-empty-p filename))) filename)
       ((neoment-message-is-sticker message) "Sticker")
       (t (pcase (plist-get attachment :type)
            ('image "Image")
            ('audio "Audio")
            ('video "Video")
            ('location "Location")
            (_ "File")))))))

(defun neoment-room--activity-newer-p (activity timestamp age)
  "Return non-nil when TIMESTAMP and AGE are newer than ACTIVITY.
Newer means a greater timestamp, or an equal one with a smaller age."
  (let ((last-ts (or (plist-get activity :timestamp) 0))
        (last-age (or (plist-get activity :age) 0)))
    (or (< last-ts timestamp)
        (and activity (= last-ts timestamp) (> last-age (or age 0))))))

(defun neoment-room-set-last-activity (room timestamp event-id age)
  "Update the last activity of ROOM with TIMESTAMP, EVENT-ID and AGE."
  (when (neoment-room--activity-newer-p (neoment-room-last-activity room)
                                        timestamp age)
    (setf (neoment-room-last-activity room)
          (list :timestamp timestamp :event-id event-id :age (or age 0)))))

(defun neoment-room-set-encryption (room value)
  "Set the encryption of ROOM to VALUE, `encrypted' or `unencrypted'.
An encrypted room stays encrypted: encryption cannot be turned off, so
a late answer saying otherwise is ignored.  Return non-nil when the
value changed."
  (unless (or (eq (neoment-room-encryption room) value)
              (eq (neoment-room-encryption room) 'encrypted))
    (setf (neoment-room-encryption room) value)
    t))

(defun neoment-encryption-settings-from-content (content)
  "Return the settings in the `m.room.encryption' CONTENT, as an alist.
It has an `algorithm', which is empty when it is missing or invalid, and
the valid ones of `rotation_period_ms' and `rotation_period_msgs'."
  (let* ((content (and (consp content) content))
         (algorithm (alist-get 'algorithm content)))
    `((algorithm . ,(if (stringp algorithm) algorithm ""))
      ,@(cl-loop for key in '(rotation_period_ms rotation_period_msgs)
                 for value = (alist-get key content)
                 when (and (natnump value) (fixnump value))
                 collect (cons key value)))))

(defun neoment-room-encrypted-p (room)
  "Return non-nil when ROOM, a joined room or nil, is known to be encrypted."
  (and room (eq (neoment-room-encryption room) 'encrypted)))

(defun neoment-room-set-unread-activity (room timestamp event-id age)
  "Update the unread activity of ROOM with TIMESTAMP, EVENT-ID and AGE.
Unread activity is the newest main-timeline message from another user."
  (when (neoment-room--activity-newer-p (neoment-room-unread-activity room)
                                        timestamp age)
    (setf (neoment-room-unread-activity room)
          (list :timestamp timestamp :event-id event-id :age (or age 0)))))

;;;; Display names and presence

(defun neoment--set-name-if-newer (table user-id name timestamp)
  "Store (NAME . TIMESTAMP) for USER-ID in TABLE unless a newer entry exists.
A NAME that is not a string is stored as nil.  Older entries never
replace newer ones; a nil TIMESTAMP counts as 0."
  (let ((old (gethash user-id table)))
    (when (or (null old) (>= (or timestamp 0) (or (cdr old) 0)))
      (puthash user-id (cons (and (stringp name) name) (or timestamp 0)) table))))

(defun neoment-set-display-name (user-id name timestamp)
  "Record NAME as the global profile display name of USER-ID at TIMESTAMP.
Older names never replace newer ones.  Names from member events are
kept per room, see `neoment-room-set-member-name'."
  (neoment--set-name-if-newer (neoment-client-display-names neoment--client)
                              user-id name timestamp))

(defun neoment-remember-display-name (user-id name)
  "Record NAME as the global profile name of USER-ID when none is known.
NAME comes from a source less reliable than the profile, such as the
user directory, so it never replaces an entry already stored, not even
a cached \"no name\".  NAME is stored only when it is a non-empty
string.  Return non-nil when it was stored."
  (when (and neoment--client (stringp user-id)
             (stringp name) (not (string-empty-p name)))
    (let ((table (neoment-client-display-names neoment--client)))
      (unless (gethash user-id table)
        (puthash user-id (cons name 0) table)
        t))))

(defun neoment-forget-display-name (user-id)
  "Forget the global profile display name of USER-ID.
The next lookup that needs it fetches it again."
  (when neoment--client
    (remhash user-id (neoment-client-display-names neoment--client))))

(defun neoment-apply-own-display-name (name &optional old)
  "Apply NAME as the logged-in user's new display name, before sync does.
NAME is a string, or nil for no name.  OLD is the previous profile
display name, as loaded from the server; when nil, the cached global
name is used instead.  The global profile name becomes NAME, and so
does the user's name in every joined room where it equals OLD; other
room names are room-specific (room nicknames) and kept.
The stored timestamps are kept, so a later member event from sync still
replaces these names."
  (when-let* ((user (neoment-user-id)))
    (let* ((names (neoment-client-display-names neoment--client))
           (cached (gethash user names))
           (old-name (or (and (stringp old) old) (car cached)))
           (name (and (stringp name) name)))
      (puthash user (cons name (or (cdr cached) 0)) names)
      (dolist (room (hash-table-values (neoment-client-rooms neoment--client)))
        (let* ((members (neoment-room-member-names room))
               (entry (gethash user members)))
          (when (and entry (equal (car entry) old-name))
            (puthash user (cons name (cdr entry)) members))))
      (neoment-client-mark-room-changed nil))))

(defun neoment-apply-own-room-display-name (room-id name)
  "Apply NAME as the logged-in user's name in the joined room ROOM-ID.
NAME is a string, or nil for no room name.  Only that room changes: the
global profile name and other rooms are kept.  The stored timestamp is
kept (0 when none), so a later member event from sync still replaces
the name."
  (when-let* ((user (neoment-user-id))
              (room (neoment-has-room room-id)))
    (let* ((members (neoment-room-member-names room))
           (entry (gethash user members)))
      (puthash user (cons (and (stringp name) name) (or (cdr entry) 0)) members)
      (neoment-client-mark-room-changed room-id))))

(defun neoment-room-set-member-name (room user-id name timestamp)
  "Record NAME as the display name of USER-ID in ROOM at TIMESTAMP.
A NAME that is not a string clears the room name.  Older entries never
replace newer ones."
  (neoment--set-name-if-newer (neoment-room-member-names room)
                              user-id name timestamp))

(defun neoment-room-history-may-set-member-name-p (room user-id timestamp)
  "Return non-nil when a history name of USER-ID at TIMESTAMP may be stored.
History may fill in a name unknown in ROOM when no global profile name
of USER-ID is known either: an old history name must not hide a current
profile name.  History may also replace (or clear) a room name from an
older member event.  An entry stored with timestamp 0 came from
`joined_members' and is current, so history never replaces it."
  (let ((old (gethash user-id (neoment-room-member-names room))))
    (if (null old)
        (not (car (gethash user-id (neoment-client-display-names neoment--client))))
      (and (> (or (cdr old) 0) 0)
           (>= (or timestamp 0) (cdr old))))))

(defun neoment--room-member-name (user-id room-id)
  "Return the display name string of USER-ID in ROOM-ID, or nil.
ROOM-ID may be a joined, an invited or a previewed room, looked up in
that order: a room that does not name USER-ID falls through to the next."
  (when (and neoment--client user-id room-id)
    (let ((room (neoment-has-room room-id))
          (invited (neoment-has-invited-room room-id))
          (preview (neoment-preview-room-get room-id)))
      (or (and room
               (let ((name (car (gethash user-id (neoment-room-member-names room)))))
                 (and (stringp name) name)))
          (and invited
               (let ((name (cdr (assoc user-id (neoment-invited-room-members invited)))))
                 ;; Invited members without a name are stored under their id.
                 (and (stringp name) (not (equal name user-id)) name)))
          (and preview
               (let ((name (car (gethash user-id (neoment-room-member-names preview)))))
                 (and (stringp name) name)))))))

(defun neoment-has-display-name (user-id &optional room-id)
  "Return non-nil when the display name of USER-ID is known.
With ROOM-ID, the name in that room counts too."
  (and neoment--client
       (or (neoment--room-member-name user-id room-id)
           (car (gethash user-id (neoment-client-display-names neoment--client))))
       t))

(defun neoment-known-display-name (user-id &optional room-id)
  "Return the already known display name of USER-ID, or USER-ID itself.
With ROOM-ID, the name in that room comes first, then the global profile
name.  An empty name counts as no name, as in `neoment-member-label'.
Unlike `neoment-display-name', an unknown name is never fetched."
  (let ((nonempty (lambda (name)
                    (and (stringp name) (not (string-empty-p name)) name))))
    (or (funcall nonempty (neoment--room-member-name user-id room-id))
        (and neoment--client user-id
             (funcall nonempty
                      (car (gethash user-id
                                    (neoment-client-display-names neoment--client)))))
        user-id)))

(defun neoment-display-name (user-id &optional room-id)
  "Return the display name of USER-ID, or USER-ID itself.
With ROOM-ID, the name in that room comes first, then the global profile
name.  An unknown profile name is fetched in the background."
  (or (neoment--room-member-name user-id room-id)
      (let ((entry (and neoment--client user-id
                        (gethash user-id
                                 (neoment-client-display-names neoment--client)))))
        (cond
         ((car entry))
         (t
          (when (and user-id neoment-client-fetch-display-name-function
                     (not entry))
            (funcall neoment-client-fetch-display-name-function user-id))
          user-id)))))

(defun neoment-set-presence (user-id presence)
  "Record PRESENCE (a plist) for USER-ID."
  (puthash user-id presence (neoment-client-presence neoment--client)))

(defun neoment-get-presence (user-id)
  "Return the presence plist of USER-ID, or nil."
  (and neoment--client
       (gethash user-id (neoment-client-presence neoment--client))))

;;;; Derived room rules

(defun neoment--any-room (room-id)
  "Return the joined or invited room ROOM-ID, or nil."
  (or (neoment-has-room room-id) (neoment-has-invited-room room-id)))

(defun neoment-room-members-list (room)
  "Return the member ids of ROOM, in insertion order."
  (let (ids)
    (maphash (lambda (k _) (push k ids)) (neoment-room-members room))
    (nreverse ids)))

(defun neoment--hash-keys (table)
  "Return the keys of the hash TABLE, in insertion order."
  (let (keys)
    (maphash (lambda (k _) (push k keys)) table)
    (nreverse keys)))

(defun neoment-room-invited-list (room)
  "Return the ids of the users invited to ROOM, in insertion order."
  (neoment--hash-keys (neoment-room-invited room)))

(defun neoment-room-banned-list (room)
  "Return the ids of the users banned from ROOM, in insertion order."
  (neoment--hash-keys (neoment-room-banned room)))

(defun neoment-room-set-membership (room user-id membership)
  "Record MEMBERSHIP for USER-ID in ROOM.
USER-ID moves into the joined members for \"join\", the invited users
for \"invite\" and the banned users for \"ban\", and out of the other
two sets; any other MEMBERSHIP, such as \"leave\" or \"knock\", removes
it from all three."
  (when (stringp user-id)
    (dolist (entry `(("join" . ,(neoment-room-members room))
                     ("invite" . ,(neoment-room-invited room))
                     ("ban" . ,(neoment-room-banned room))))
      (if (equal membership (car entry))
          (puthash user-id t (cdr entry))
        (remhash user-id (cdr entry))))))

(defun neoment-room-note-live-membership (room user-id membership)
  "Record MEMBERSHIP for USER-ID in ROOM from a live member event.
Like `neoment-room-set-membership', and also note when it happened,
so that a members snapshot requested earlier does not undo it; see
`neoment-room-membership-changed-since-p'."
  (when (stringp user-id)
    (neoment-room-set-membership room user-id membership)
    (puthash user-id (neoment--now-ms) (neoment-room-membership-times room))))

(defun neoment-room-membership-changed-since-p (room user-id time)
  "Return non-nil when a live event changed USER-ID's membership in ROOM.
Only changes at or after TIME, in ms (`neoment--now-ms'), count."
  (>= (gethash user-id (neoment-room-membership-times room) -1) time))

(defun neoment-room-apply-members (room events memberships started)
  "Replace the users of ROOM with one of MEMBERSHIPS with those of EVENTS.
MEMBERSHIPS is a list of \"join\", \"invite\" and \"ban\".  EVENTS are the
`m.room.member' events of a snapshot requested at STARTED, in ms.  A user
whose membership changed live since STARTED keeps the membership the live
event gave.  Display names are stored at timestamp 0, without replacing a
name set by a live event since STARTED."
  (let ((names (neoment-room-member-names room))
        (live (lambda (user)
                (neoment-room-membership-changed-since-p room user started))))
    (dolist (membership memberships)
      (let ((users (pcase-exhaustive membership
                     ("join" (neoment-room-members room))
                     ("invite" (neoment-room-invited room))
                     ("ban" (neoment-room-banned room)))))
        (dolist (user (neoment--hash-keys users))
          (unless (funcall live user)
            (remhash user users)))))
    (dolist (event events)
      (let* ((user (alist-get 'state_key event))
             (content (alist-get 'content event))
             (content (and (consp content) content))
             (membership (alist-get 'membership content))
             (name (alist-get 'displayname content))
             (old (and (stringp user) (gethash user names))))
        (when (and (stringp user) (member membership memberships)
                   (not (funcall live user)))
          (neoment-room-set-membership room user membership)
          (when (and (stringp name)
                     (not (and old (> (or (cdr old) 0) started))))
            (puthash user (cons name 0) names)))))))

(defun neoment-room-membership (room user-id)
  "Return the known membership of USER-ID in ROOM, or nil.
It is \"join\", \"invite\" or \"ban\"."
  (cond
   ((gethash user-id (neoment-room-members room)) "join")
   ((gethash user-id (neoment-room-invited room)) "invite")
   ((gethash user-id (neoment-room-banned room)) "ban")))

(defun neoment--display-name-from-members (member-names)
  "Return a room name made of MEMBER-NAMES (other members only)."
  (let* ((n (length member-names))
         (shown (seq-take member-names 2))
         (name (string-join shown ", ")))
    (when (> n 2)
      (setq name (format "%s and %d others" name (- n 2))))
    name))

(defun neoment--name-from-heroes (summary &optional room-id)
  "Return a room name built from the heroes SUMMARY, or nil.
Hero names are looked up in ROOM-ID."
  (let* ((heroes (plist-get summary :heroes))
         (joined (or (plist-get summary :joined) 0))
         (invited (or (plist-get summary :invited) 0))
         (total (+ joined invited))
         (names (mapcar (lambda (id) (neoment-display-name id room-id)) heroes)))
    ;; The empty room case is checked first: with one member or less,
    ;; any number of heroes would otherwise satisfy the first rule.
    (cond
     ((<= total 1)
      (pcase (length names)
        (0 "Empty room")
        (1 (format "Empty room (was %s)" (car names)))
        (n (format "Empty room (was %s and %d others)" (car names) (1- n)))))
     ((and names (>= (length names) (1- total)))
      (string-join names ", "))
     (names
      (format "%s and %d others"
              (string-join (seq-take names 2) ", ")
              (- total (length (seq-take names 2))))))))

(defun neoment-room-display-name (room-id)
  "Return the display name of the joined or invited room ROOM-ID.
A room previewed without joining comes after those."
  (let ((room (or (neoment--any-room room-id) (neoment-preview-room-get room-id)))
        (user (neoment-user-id)))
    (cond
     ((null room) room-id)
     ((neoment-invited-room-p room)
      (cond
       ((not (equal (neoment-invited-room-name room) room-id))
        (neoment-invited-room-name room))
       ((neoment-invited-room-alias room))
       (t
        (let ((names (delq nil
                           (mapcar (lambda (pair)
                                     (unless (equal (car pair) user)
                                       (cdr pair)))
                                   (neoment-invited-room-members room)))))
          (if names (neoment--display-name-from-members names) "Empty room")))))
     ((not (equal (neoment-room-name room) room-id))
      (neoment-room-name room))
     ((car (neoment-room-aliases room)))
     ((and (neoment-room-summary room)
           (neoment--name-from-heroes (neoment-room-summary room) room-id)))
     (t
      (let ((names (mapcar (lambda (id) (neoment-display-name id room-id))
                           (seq-remove (lambda (id) (equal id user))
                                       (neoment-room-members-list room)))))
        (if names (neoment--display-name-from-members names) "Empty room"))))))

(defun neoment-room-is-space (room-id)
  "Return non-nil when the joined room ROOM-ID is a space.
It is one when its `m.room.create' type is \"m.space\", so a space
without children stays a space, or when it has children, for a room
whose type is not known (from a cache of an older version)."
  (let ((room (neoment-has-room room-id)))
    (and room
         (or (equal (neoment-room-room-type room) "m.space")
             (neoment-room-space-rooms room))
         t)))

(defun neoment-room-space (room-id)
  "Return the first space room that lists ROOM-ID as a child, or nil."
  (let* ((cache (neoment-client-space-cache neoment--client))
         (cached (gethash room-id cache 'none)))
    (if (not (eq cached 'none))
        (and cached (neoment-has-room cached))
      (let ((space (seq-find (lambda (r)
                               (member room-id (neoment-room-space-rooms r)))
                             (neoment-rooms))))
        (puthash room-id (and space (neoment-room-id space)) cache)
        space))))

(defun neoment-room-space-name (room-id)
  "Return the display name of the space of ROOM-ID, or nil."
  (let ((space (neoment-room-space room-id)))
    (and space (neoment-room-display-name (neoment-room-id space)))))

(defun neoment-room-display-name-with-space (room-id)
  "Return \"<Space>/<Room>\" for ROOM-ID, or just the room name."
  (let ((name (neoment-room-display-name room-id))
        (space (neoment-room-space-name room-id)))
    (if (and space (not (string-empty-p space)))
        (format "%s/%s" space name)
      name)))

(defun neoment-room-add-space-child (room child-id)
  "Add CHILD-ID to the children of the space ROOM.
Return non-nil when CHILD-ID was not a child yet."
  (unless (member child-id (neoment-room-space-rooms room))
    (setf (neoment-room-space-rooms room)
          (append (neoment-room-space-rooms room) (list child-id)))
    (clrhash (neoment-client-space-cache neoment--client))
    t))

(defun neoment-room-remove-space-child (room child-id)
  "Remove CHILD-ID from the children of the space ROOM.
Return non-nil when CHILD-ID was a child."
  (when (member child-id (neoment-room-space-rooms room))
    (setf (neoment-room-space-rooms room)
          (remove child-id (neoment-room-space-rooms room)))
    (clrhash (neoment-client-space-cache neoment--client))
    t))

(defun neoment-room-is-member-p (room-id &optional user-id)
  "Return non-nil when USER-ID (default: the user) is a member of ROOM-ID."
  (let ((room (neoment-has-room room-id)))
    (and room
         (gethash (or user-id (neoment-user-id)) (neoment-room-members room))
         t)))

(defun neoment-user-rooms ()
  "Return the ids of the rooms the user belongs to or is invited to."
  (append (mapcar #'neoment-room-id
                  (seq-filter (lambda (r)
                                (neoment-room-is-member-p (neoment-room-id r)))
                              (neoment-rooms)))
          (mapcar #'neoment-invited-room-id (neoment-invited-rooms))))

(defun neoment-room--pending-event-timestamp (room id)
  "Return the timestamp of the pending event ID in ROOM, or nil."
  (catch 'found
    (maphash (lambda (_target events)
               (dolist (event events)
                 (when (equal (alist-get 'event_id event) id)
                   (let ((ts (alist-get 'origin_server_ts event)))
                     (when (numberp ts)
                       (throw 'found ts))))))
             (neoment-room-pending-events room))
    nil))

(defun neoment-room-event-timestamp (room id)
  "Return the timestamp of the event ID in ROOM, or nil when not known.
Look in the raw events table first, which holds edit events under their
own id, then in the pending events, then in the messages, then in the
recent event ids remembered while ROOM is untracked."
  (when id
    (or (alist-get 'origin_server_ts (gethash id (neoment-room-events room)))
        (neoment-room--pending-event-timestamp room id)
        (when-let* ((message (neoment-room-find-message room id)))
          ;; Found by its edit id: the edit's own timestamp.
          (if (equal (neoment-message-effective-id message) id)
              (neoment-message-timestamp message)
            (plist-get (neoment-message-edit-data message) :timestamp)))
        (neoment-room-remembered-event-timestamp room id))))

(defun neoment-room--kept-timestamp-for (room id)
  "Return the kept fully read timestamp of ROOM when it belongs to ID."
  (let ((kept (neoment-room-fully-read-ts room)))
    (and id kept (equal (car kept) id) (cdr kept))))

(defun neoment-room-kept-fully-read-timestamp (room)
  "Return the kept timestamp of the fully read event of ROOM, or nil.
It is used only while it belongs to the current fully read event id."
  (neoment-room--kept-timestamp-for room (neoment-room-fully-read room)))

(defun neoment-room-set-fully-read (room id &optional ts)
  "Set the fully read marker of ROOM to the event ID.
Keep the timestamp of ID: TS when it is a number, else the one found by
`neoment-room-event-timestamp', else the one already kept for ID.  When
none is known, drop the kept timestamp."
  (let ((ts (or (and (numberp ts) ts)
                (let ((live (neoment-room-event-timestamp room id)))
                  (and (numberp live) live))
                (neoment-room--kept-timestamp-for room id))))
    (setf (neoment-room-fully-read room) id
          (neoment-room-fully-read-ts room) (and id ts (cons id ts)))))

(defun neoment-room-fully-read-timestamp (room)
  "Return the timestamp of the fully read event of ROOM, or nil.
Prefer the loaded or pending event, else use the kept timestamp."
  (let ((live (neoment-room-event-timestamp room (neoment-room-fully-read room))))
    (if (numberp live)
        live
      (neoment-room-kept-fully-read-timestamp room))))

(defun neoment-room-record-fully-read-event (room event)
  "Keep the timestamp of EVENT when it is the fully read event of ROOM."
  (let ((id (alist-get 'event_id event))
        (ts (alist-get 'origin_server_ts event))
        (kept (neoment-room-fully-read-ts room)))
    (when (and id (numberp ts)
               (equal id (neoment-room-fully-read room))
               (not (equal (car kept) id)))
      (setf (neoment-room-fully-read-ts room) (cons id ts)))))

(defun neoment-room--marker-covers-p (room activity id fallback-ts)
  "Return non-nil when the marker on event ID is at or after ACTIVITY.
ACTIVITY is a plist (:timestamp :event-id :age) of ROOM.  When the event
of ID is not loaded, compare FALLBACK-TS instead, if non-nil."
  (and id
       (or (equal id (plist-get activity :event-id))
           (let ((ts (or (neoment-room-event-timestamp room id) fallback-ts))
                 (activity-ts (plist-get activity :timestamp)))
             (and (numberp ts) (numberp activity-ts) (>= ts activity-ts))))))

(defun neoment-room-unread-p (room)
  "Return non-nil when ROOM is unread.
ROOM is unread when marked so, or when it has unread activity and neither
its read receipt nor its fully read marker is at or after it.  When the
receipt's event is not loaded, use the event timestamp recorded with the
receipt, else the time the receipt was sent.  When the fully read event
is not loaded or pending, use its kept timestamp, if any."
  (or (eq (neoment-room-unread room) t)
      (let ((activity (neoment-room-unread-activity room))
            (receipt (neoment-room-read-receipt room)))
        (and (plist-get activity :event-id)
             (not (neoment-room--marker-covers-p
                   room activity (plist-get receipt :event-id)
                   (or (plist-get receipt :event-ts) (plist-get receipt :ts))))
             (not (neoment-room--marker-covers-p
                   room activity (neoment-room-fully-read room)
                   (neoment-room-kept-fully-read-timestamp room)))))))

(defun neoment-room-set-read-receipt (room receipt)
  "Set the read RECEIPT of ROOM.
When ROOM has no fully read marker, use the receipt's event."
  (setf (neoment-room-read-receipt room) receipt)
  (unless (neoment-room-fully-read room)
    (neoment-room-set-fully-read room (plist-get receipt :event-id)
                                 (plist-get receipt :event-ts))))

(defun neoment-room-clear-read-hold (room)
  "Remove ROOM's read marker hold on the room timeline, if any.
Holds are set by `neoment-room-set-read-marker'."
  (remhash "main" (neoment-room-read-holds room)))

(defun neoment-room-thread-receipts (room thread)
  "Return the receipts of THREAD in ROOM, or nil when it has none.
THREAD is \"main\" or a thread root id.  The result is a hash table of
user id -> plist (:event-id :ts :event-ts)."
  (gethash thread (neoment-room-receipts room)))

(defun neoment-room-other-members (room)
  "Return an alist (ID . NAME) of the members of ROOM except the user."
  (let ((user (neoment-user-id))
        (room-id (neoment-room-id room)))
    (mapcar (lambda (id) (cons id (neoment-display-name id room-id)))
            (seq-remove (lambda (id) (equal id user))
                        (neoment-room-members-list room)))))

;;;; Power levels

(defconst neoment-no-post-permission-message
  "You do not have permission to post to this room"
  "Notice and error shown where the user cannot send messages.")

(defconst neoment-encrypted-room-message
  "This room is encrypted; Neoment can only send text messages and replies in it for now"
  "Error shown where a send is refused because the room is encrypted.")

(defconst neoment-encryption-unknown-message
  "Could not check whether the room is encrypted"
  "Error shown when a room's encryption is unknown and its fetch failed.")

(declare-function neoment-storage-file "neoment-storage")

(defun neoment-crypto-default-program-p ()
  "Return non-nil when `neoment-crypto-program' has its default value."
  (equal neoment-crypto-program "neoment-crypto"))

(defun neoment-crypto-installed-file ()
  "Return the file name `neoment-crypto-install' gives the encryption helper."
  (neoment-storage-file (if (eq system-type 'windows-nt)
                            "bin/neoment-crypto.exe"
                          "bin/neoment-crypto")))

(defun neoment-crypto-program-file ()
  "Return the file name of the encryption helper to run, or nil without one."
  (let ((installed (neoment-crypto-installed-file)))
    (cond ((null neoment-crypto-program) nil)
          ((and (neoment-crypto-default-program-p)
                (file-regular-p installed)
                (file-executable-p installed))
           installed)
          (t (executable-find neoment-crypto-program)))))

(defun neoment-encryption-installed-p ()
  "Return non-nil when the encryption helper is found."
  (and (neoment-crypto-program-file) t))

(declare-function neoment-crypto-status "neoment-crypto")

(defun neoment-undecryptable-text (&optional reason)
  "Return the text shown in place of an encrypted message.
REASON is why it could not be decrypted, a code of the encryption helper
or `unsupported', or nil when it was not tried."
  (pcase reason
    ('nil (if (not (neoment-encryption-installed-p))
              (concat "Unable to decrypt: encryption support is not installed"
                      (and (neoment-crypto-default-program-p)
                           " (M-x neoment-crypto-install)"))
            (pcase (neoment-crypto-status)
              ('ready "Decrypting…")
              ('starting "Unable to decrypt yet: encryption is starting")
              (_ "Unable to decrypt: encryption is off"))))
    ('unsupported "Unsupported encrypted event")
    ("missing_key" "Unable to decrypt message (waiting for keys)")
    ("withheld" "Unable to decrypt message (the sender withheld the key)")
    ("withheld_unverified"
     "Unable to decrypt message (the sender only sends keys to verified sessions)")
    ("unknown_index" "Unable to decrypt message (this session got the key too late)")
    ("mismatched_sender" "Unable to decrypt message (the key belongs to another user)")
    (_ "Unable to decrypt message")))

(defconst neoment-encrypted-message-label "Encrypted message"
  "Text naming an encrypted message in the room list and notifications.")

(defun neoment--power-level (value)
  "Return VALUE as a power level, or nil when it is not one.
Integers and strings holding an integer, surrounding whitespace
aside, count as levels."
  (cond
   ((integerp value) value)
   ((stringp value)
    (let ((trimmed (string-trim value)))
      (and (string-match-p "\\`[+-]?[0-9]+\\'" trimmed)
           (string-to-number trimmed))))))

(defun neoment--power-level-map (value)
  "Return the parsed JSON object VALUE as an alist (STRING . LEVEL).
Entries whose level is not a power level are dropped."
  (and (consp value)
       (delq nil (mapcar (lambda (pair)
                           (and (consp pair)
                                (symbolp (car pair))
                                (car pair)
                                (let ((level (neoment--power-level (cdr pair))))
                                  (and level (cons (symbol-name (car pair)) level)))))
                         value))))

(defun neoment-power-levels-from-content (content)
  "Return the power levels of the `m.room.power_levels' CONTENT.
The result is a plist (:users ALIST :users-default N :events ALIST
:events-default N :state-default N :invite N :kick N :ban N :redact N
:notifications ALIST), whose alists map strings to integers.  Values
that are not power levels are absent, except the ones with a Matrix
default, which take it when CONTENT has no valid value: `:state-default'
50, `:invite' 0, `:kick' 50, `:ban' 50, `:redact' 50 and the \"room\"
entry of `:notifications' 50.  Even an empty CONTENT gives a plist,
which means known power levels."
  (let ((content (and (consp content) content)))
    (cl-flet ((level (key default)
                (or (neoment--power-level (alist-get key content)) default)))
      (list :users (neoment--power-level-map (alist-get 'users content))
            :users-default (neoment--power-level (alist-get 'users_default content))
            :events (neoment--power-level-map (alist-get 'events content))
            :events-default (neoment--power-level (alist-get 'events_default content))
            :state-default (level 'state_default 50)
            :invite (level 'invite 0)
            :kick (level 'kick 50)
            :ban (level 'ban 50)
            :redact (level 'redact 50)
            :notifications
            (let ((notifications (neoment--power-level-map
                                  (alist-get 'notifications content))))
              (if (assoc "room" notifications)
                  notifications
                (append notifications (list (cons "room" 50)))))))))

(defun neoment--levels-notification-level (levels key)
  "Return the level LEVELS require for the notification KEY, a string.
It is nil when LEVELS have no level for KEY."
  (cdr (assoc key (plist-get levels :notifications))))

(defun neoment-creators-from-create-event (event)
  "Return the privileged creators of the `m.room.create' EVENT.
They are the sender and the `additional_creators' when the room version
is an integer string of 12 or more, and nil otherwise."
  (let* ((content (alist-get 'content event))
         (version (and (consp content) (alist-get 'room_version content))))
    (when (and (stringp version)
               (string-match-p "\\`[0-9]+\\'" version)
               (>= (string-to-number version) 12))
      (let ((additional (alist-get 'additional_creators content)))
        (delete-dups
         (seq-filter #'stringp
                     (cons (alist-get 'sender event)
                           (and (listp additional) additional))))))))

(defun neoment-room-type-from-create-content (content)
  "Return the room type in the `m.room.create' CONTENT, or nil.
It is the `type' string, such as \"m.space\"."
  (let ((type (and (consp content) (alist-get 'type content))))
    (and (stringp type) type)))

(defun neoment-room-predecessor-from-create-event (event)
  "Return the predecessor of the `m.room.create' EVENT, or nil.
The result is a plist (:room-id R :event-id E :sender S): R is the
`room_id' of the `predecessor' object in the content, E its `event_id'
\(left out when it is not a non-empty string) and S the sender of EVENT
\(left out when EVENT has none).
It is nil when `predecessor' is missing, is not an object, or has no
non-empty `room_id' string."
  (let* ((content (alist-get 'content event))
         (predecessor (and (consp content) (alist-get 'predecessor content)))
         (room-id (and (consp predecessor) (proper-list-p predecessor)
                       (alist-get 'room_id predecessor)))
         (event-id (and room-id (alist-get 'event_id predecessor)))
         (sender (alist-get 'sender event)))
    (when (and (stringp room-id) (not (string-empty-p room-id)))
      (append (list :room-id room-id)
              (and (stringp event-id) (not (string-empty-p event-id))
                   (list :event-id event-id))
              (and (stringp sender) (list :sender sender))))))

(defun neoment-room-version-from-create-content (content)
  "Return the room version in the `m.room.create' CONTENT.
It is the `room_version' string, \"1\" when CONTENT has none (the
Matrix default), and nil when it is present but not a string."
  (let* ((content (and (consp content) content))
         (entry (assq 'room_version content)))
    (cond
     ((null entry) "1")
     ((stringp (cdr entry)) (cdr entry)))))

(defun neoment-room-version-number (version)
  "Return VERSION as a number when it is a numeric version, else nil.
VERSION is a string or a symbol, such as the keys of the
`m.room_versions' capability."
  (let ((name (if (and version (symbolp version)) (symbol-name version) version)))
    (and (stringp name)
         (string-match-p "\\`[0-9]+\\'" name)
         (string-to-number name))))

(defun neoment-room-versions-from-capabilities (capabilities)
  "Return the room versions of the server CAPABILITIES, or nil.
CAPABILITIES is the parsed `capabilities' object.  The result is a
plist (:default DEFAULT :available AVAILABLE): DEFAULT is the default
version string (or nil) and AVAILABLE a list of (VERSION . STABILITY)
strings, such as (\"10\" . \"stable\").  Nil when CAPABILITIES has
no `m.room_versions' or it lists no available version."
  (let* ((versions (and (consp capabilities)
                        (alist-get 'm.room_versions capabilities)))
         (available (and (consp versions)
                         (proper-list-p (alist-get 'available versions))
                         (alist-get 'available versions)))
         (default (and (consp versions) (alist-get 'default versions)))
         (pairs (delq nil
                      (mapcar
                       (lambda (pair)
                         (and (consp pair)
                              (let ((name (if (symbolp (car pair))
                                              (symbol-name (car pair))
                                            (car pair))))
                                (and (stringp name)
                                     (cons name (and (stringp (cdr pair))
                                                     (cdr pair)))))))
                       available))))
    (when pairs
      (list :default (cond ((stringp default) default)
                           ((and default (symbolp default)) (symbol-name default)))
            :available pairs))))

(defun neoment-join-rules-from-content (content)
  "Return the join rules of the `m.room.join_rules' CONTENT, or nil.
The result is a plist (:rule RULE :allow IDS): RULE is the `join_rule'
string and IDS the `room_id' strings of the `allow' entries whose
`type' is `m.room_membership'.  Nil when `join_rule' is not a string."
  (let* ((content (and (consp content) content))
         (rule (alist-get 'join_rule content))
         (allow (alist-get 'allow content)))
    (when (stringp rule)
      (list :rule rule
            :allow (and (proper-list-p allow)
                        (delq nil
                              (mapcar (lambda (entry)
                                        (and (consp entry)
                                             (proper-list-p entry)
                                             (equal (alist-get 'type entry)
                                                    "m.room_membership")
                                             (stringp (alist-get 'room_id entry))
                                             (alist-get 'room_id entry)))
                                      allow)))))))

(defun neoment--alias-string (value)
  "Return the string VALUE on one trimmed line, or nil when it is blank.
A VALUE that is not a string counts as blank."
  (and (stringp value)
       (let ((trimmed (string-trim (replace-regexp-in-string "[\n\r]+" " " value))))
         (and (not (string-empty-p trimmed)) trimmed))))

(defun neoment-canonical-alias-from-content (content)
  "Return the published addresses of the `m.room.canonical_alias' CONTENT.
The result is a plist (:alias MAIN :alt ALTS): MAIN is the trimmed
`alias' string, or nil when it is missing or blank, and ALTS the trimmed
`alt_aliases' strings, blank and non-string entries dropped."
  (let* ((content (and (consp content) content))
         (alt (alist-get 'alt_aliases content)))
    (list :alias (neoment--alias-string (alist-get 'alias content))
          :alt (delq nil (mapcar #'neoment--alias-string
                                 (cond ((vectorp alt) (append alt nil))
                                       ((proper-list-p alt) alt)))))))

(defun neoment-canonical-alias-list (canonical-alias)
  "Return the addresses of CANONICAL-ALIAS, the main address first.
CANONICAL-ALIAS is a plist of `neoment-canonical-alias-from-content'.
The list is fresh: changing it leaves CANONICAL-ALIAS as it is."
  (let ((main (plist-get canonical-alias :alias)))
    (append (and main (list main)) (copy-sequence (plist-get canonical-alias :alt)))))

(defun neoment-read-alias-localpart (label)
  "Ask for the localpart of a room address with LABEL and return it.
The prompt is \"LABEL: #\".  A leading `#' is dropped; a blank answer,
or one with `:' or whitespace, is asked again."
  (let ((prompt (concat label ": #"))
        alias)
    (while (let ((answer (string-trim (read-string prompt))))
             (setq alias (string-trim (string-remove-prefix "#" answer)))
             (or (string-empty-p alias)
                 (string-match-p "[:[:space:]]" alias)))
      (setq prompt (concat label " (no spaces or ':'): #")))
    alias))

(defconst neoment-join-rule-min-versions
  '(("knock" . 7) ("restricted" . 8) ("knock_restricted" . 10))
  "Join rules and the first room version that supports each.
Rules not listed, such as `public' and `invite', are always supported.")

(defun neoment-join-rule-supported-p (rule version)
  "Return non-nil when the join RULE is supported by the room VERSION.
A VERSION that is nil or not an integer string supports every rule."
  (let ((min (alist-get rule neoment-join-rule-min-versions nil nil #'equal)))
    (or (null min)
        (not (stringp version))
        (not (string-match-p "\\`[0-9]+\\'" version))
        (>= (string-to-number version) min))))

(defun neoment-join-rules-access-label (join-rules)
  "Return who can join, according to JOIN-RULES, as shown to the user.
JOIN-RULES is a plist of `neoment-join-rules-from-content', or nil when
unknown.  Allowed spaces are named by their display name when joined,
else by their id; with none, the restricted rules say \"Space members\"."
  (let* ((rule (plist-get join-rules :rule))
         (spaces (lambda ()
                   (mapconcat (lambda (id)
                                (if (neoment-has-room id)
                                    (neoment-room-display-name id)
                                  id))
                              (plist-get join-rules :allow) ", "))))
    (pcase rule
      ('nil "Unknown")
      ("public" "Public (anyone can join)")
      ("invite" "Invite only")
      ("knock" "Ask to join")
      ("restricted" (if (plist-get join-rules :allow)
                        (format "Members of %s" (funcall spaces))
                      "Space members"))
      ("knock_restricted" (if (plist-get join-rules :allow)
                              (format "Members of %s, or ask to join" (funcall spaces))
                            "Space members, or ask to join"))
      (_ (format "Other (%s)" rule)))))

(defun neoment-room-can-send-p (room event-type)
  "Return non-nil when the user may send events of EVENT-TYPE in ROOM.
The user may when the power levels of ROOM are unknown, when the user
is one of its creators, or when the user's level reaches the level the
event type requires.  The user's level is `users[USER]', else
`users_default', else 0; the required level is `events[EVENT-TYPE]',
else `events_default', else 0."
  (neoment--room-level-allows-p
   room (lambda (levels)
          (or (cdr (assoc event-type (plist-get levels :events)))
              (plist-get levels :events-default)
              0))))

(defun neoment-room-can-send-state-p (room event-type)
  "Return non-nil when the user may send state events of EVENT-TYPE in ROOM.
The user may when the power levels of ROOM are unknown, when the user
is one of its creators, or when the user's level reaches the level the
event type requires.  The user's level is as for
`neoment-room-can-send-p'; the required level is `events[EVENT-TYPE]',
else `state_default', else 50."
  (neoment--room-level-allows-p
   room (lambda (levels)
          (or (cdr (assoc event-type (plist-get levels :events)))
              (plist-get levels :state-default)
              50))))

(defun neoment--room-level-allows-p (room required)
  "Return non-nil when the user's level in ROOM reaches a required level.
REQUIRED is called with the power levels of ROOM and returns the
level needed.  The result is non-nil when the power levels are
unknown, when the user is one of the creators of ROOM, or when the
user's level (`users[USER]', else `users_default', else 0) is at least
that level."
  (let ((levels (and room (neoment-room-power-levels room)))
        (user (neoment-user-id)))
    (or (null levels)
        (and user (member user (neoment-room-creators room)) t)
        (>= (or (cdr (assoc user (plist-get levels :users)))
                (plist-get levels :users-default)
                0)
            (funcall required levels)))))

;;;; Moderation rules

(defun neoment-member-label (user-id room-id)
  "Return USER-ID as prompts and messages name it in ROOM-ID.
It is \"NAME (USER-ID)\" when the user has a display name different
from the id, and USER-ID otherwise."
  (let ((name (neoment-display-name user-id room-id)))
    (if (and (stringp name) (not (string-empty-p name))
             (not (equal name user-id)))
        (format "%s (%s)" name user-id)
      user-id)))

(defun neoment--levels-member-level (levels creators user-id)
  "Return the power level of USER-ID under LEVELS and CREATORS.
It is the symbol `creator' when USER-ID is one of CREATORS, else
`users[USER-ID]', else `users_default', else 0."
  (if (and user-id (member user-id creators))
      'creator
    (or (cdr (assoc user-id (plist-get levels :users)))
        (plist-get levels :users-default)
        0)))

(defun neoment-room-member-level (room user-id)
  "Return the power level of USER-ID in ROOM.
It is the symbol `creator' for a recorded creator of ROOM (room
version 12 or later), whose power is unlimited, else `users[USER-ID]',
else `users_default', else 0."
  (neoment--levels-member-level (neoment-room-power-levels room)
                                (neoment-room-creators room)
                                user-id))

(defun neoment-room-user-level (room)
  "Return the user's own power level in ROOM.
See `neoment-room-member-level'."
  (neoment-room-member-level room (neoment-user-id)))

(defun neoment--level-compare (a b)
  "Compare the power levels A and B.
Return a negative number when A is lower than B, 0 when they are
equal and a positive number when A is higher.  The symbol `creator' is
higher than any number and equal only to itself."
  (cond
   ((and (eq a 'creator) (eq b 'creator)) 0)
   ((eq a 'creator) 1)
   ((eq b 'creator) -1)
   (t (- a b))))

(defun neoment--level< (a b)
  "Return non-nil when the power level A is lower than B.
See `neoment--level-compare'."
  (< (neoment--level-compare a b) 0))

(defun neoment--moderation-check (room levels action required target)
  "Check that the user may ACTION TARGET in ROOM under LEVELS.
LEVELS are the parsed power levels of ROOM, nil when unknown.
REQUIRED is the level ACTION needs.  TARGET is a user id, or nil to
check the user's own level only.  Return t, or a refusal message."
  (let* ((room-id (neoment-room-id room))
         (creators (neoment-room-creators room))
         (user (neoment-user-id))
         (own (neoment--levels-member-level levels creators user)))
    (cond
     ((null levels) t)
     ((neoment--level< own required)
      (format "You need power level %d to %s in %s"
              required action (neoment-room-display-name room-id)))
     ((null target) t)
     ((eq (neoment--levels-member-level levels creators target) 'creator)
      (format "You cannot %s %s: room creators have unlimited power"
              action (neoment-member-label target room-id)))
     ((not (neoment--level< (neoment--levels-member-level levels creators target)
                            own))
      (format "You cannot %s %s: their power level is not lower than yours"
              action (neoment-member-label target room-id)))
     (t t))))

(defun neoment--self-target-refusal (target action)
  "Return the refusal message for ACTION on TARGET when it is the user."
  (when (and target (equal target (neoment-user-id)))
    (pcase action
      ("kick" "You cannot kick yourself; leave the room instead")
      (_ (format "You cannot %s yourself" action)))))

(defun neoment--banned-target-refusal (room target)
  "Return the refusal message for kicking or banning TARGET when banned.
TARGET is a user id or nil; ROOM is a joined room.  Kicking a banned
user would unban them, and banning them again does nothing."
  (when (and target (equal (neoment-room-membership room target) "ban"))
    (let ((room-id (neoment-room-id room)))
      (format "%s is already banned from %s; use unban"
              (neoment-member-label target room-id)
              (neoment-room-display-name room-id)))))

(defun neoment--levels-or-default (levels key default)
  "Return the level KEY of LEVELS, or DEFAULT when absent."
  (or (plist-get levels key) default))

(defun neoment-room-can-invite-p (room)
  "Return t when the user may invite to ROOM, or a refusal message.
Inviting needs the `invite' level.  Unknown power levels allow it."
  (let ((levels (neoment-room-power-levels room)))
    (neoment--moderation-check room levels "invite"
                               (neoment--levels-or-default levels :invite 0)
                               nil)))

(defun neoment-room-can-kick-p (room target)
  "Return t when the user may kick TARGET from ROOM, or a refusal message.
Kicking needs the `kick' level and a TARGET whose level is lower than
the user's.  With TARGET nil, only the user's level is checked.  The
user is never a target, nor is a banned user.  Unknown power levels
allow it."
  (or (neoment--self-target-refusal target "kick")
      (neoment--banned-target-refusal room target)
      (let ((levels (neoment-room-power-levels room)))
        (neoment--moderation-check room levels "kick"
                                   (neoment--levels-or-default levels :kick 50)
                                   target))))

(defun neoment-room-can-ban-p (room target)
  "Return t when the user may ban TARGET from ROOM, or a refusal message.
Banning needs the `ban' level and a TARGET whose level is lower than
the user's.  With TARGET nil, only the user's level is checked.  The
user is never a target, nor is a banned user.  Unknown power levels
allow it."
  (or (neoment--self-target-refusal target "ban")
      (neoment--banned-target-refusal room target)
      (let ((levels (neoment-room-power-levels room)))
        (neoment--moderation-check room levels "ban"
                                   (neoment--levels-or-default levels :ban 50)
                                   target))))

(defun neoment-room-can-unban-p (room target)
  "Return t when the user may unban TARGET in ROOM, or a refusal message.
Unbanning needs both the `ban' and the `kick' levels and a TARGET
whose level is lower than the user's.  With TARGET nil, only the
user's level is checked.  Unknown power levels allow it."
  (let ((levels (neoment-room-power-levels room)))
    (neoment--moderation-check room levels "unban"
                               (max (neoment--levels-or-default levels :ban 50)
                                    (neoment--levels-or-default levels :kick 50))
                               target)))

(defun neoment--levels-event-level (levels event-type)
  "Return the level LEVELS require to send events of EVENT-TYPE."
  (or (cdr (assoc event-type (plist-get levels :events)))
      (plist-get levels :events-default)
      0))

(defun neoment--levels-state-level (levels event-type)
  "Return the level LEVELS require to send state events of EVENT-TYPE."
  (or (cdr (assoc event-type (plist-get levels :events)))
      (plist-get levels :state-default)
      50))

(defun neoment-room-can-redact-p (room sender)
  "Return t when the user may redact a message of SENDER in ROOM.
Otherwise return a refusal message.  The user may redact their own
message when they may send `m.room.redaction', and someone else's
when, in addition, their level is at least `redact'.  A nil SENDER
counts as someone else.  Unknown power levels allow both."
  (let* ((levels (neoment-room-power-levels room))
         (own (neoment-room-user-level room))
         (send (neoment--levels-event-level levels "m.room.redaction"))
         (redact (neoment--levels-or-default levels :redact 50)))
    (cond
     ((null levels) t)
     ((neoment--level< own send)
      (format "You need power level %d to redact messages" send))
     ((equal sender (neoment-user-id)) t)
     ((neoment--level< own redact)
      (format "You need power level %d to redact other people's messages" redact))
     (t t))))

(defun neoment-room-member-may-redact-p (room user sender)
  "Return non-nil when USER may redact a message of SENDER in ROOM.
This is `neoment-room-can-redact-p' for any member, as a boolean: USER
needs the level of `m.room.redaction' and, for a message of another
SENDER, the `redact' level too.  Unknown power levels allow it, and a
creator of ROOM always may."
  (let* ((levels (neoment-room-power-levels room))
         (level (neoment--levels-member-level levels (neoment-room-creators room)
                                              user)))
    (or (null levels)
        (eq level 'creator)
        (and (not (neoment--level< level (neoment--levels-event-level
                                          levels "m.room.redaction")))
             (or (and user (equal user sender))
                 (not (neoment--level< level (neoment--levels-or-default
                                              levels :redact 50))))))))

(defun neoment-room-can-set-level-p (room target level &optional levels)
  "Return t when the user may set the power level of TARGET to LEVEL.
Otherwise return a refusal message.  ROOM is the room, TARGET a user
id or nil, LEVEL a number or nil.  The checks use LEVELS, parsed power
levels, when non-nil, else those of ROOM.  The user needs to be
allowed to send `m.room.power_levels', LEVEL may not be above the
user's own level, and another TARGET's level must be lower than the
user's.  A creator TARGET's level never changes; a creator user may
set any other member to any level.  A nil TARGET or LEVEL skips its
checks.  Unknown power levels allow it."
  (let* ((levels (or levels (neoment-room-power-levels room)))
         (room-id (neoment-room-id room))
         (creators (neoment-room-creators room))
         (user (neoment-user-id))
         (own (neoment--levels-member-level levels creators user))
         (required (neoment--levels-state-level levels "m.room.power_levels")))
    (cond
     ((null levels) t)
     ((neoment--level< own required)
      (format "You need power level %d to change power levels in %s"
              required (neoment-room-display-name room-id)))
     ((and target (eq (neoment--levels-member-level levels creators target) 'creator))
      (format "You cannot change the power level of %s: room creators have unlimited power"
              (neoment-member-label target room-id)))
     ((eq own 'creator) t)
     ((and target (not (equal target user))
           (not (neoment--level< (neoment--levels-member-level levels creators target)
                                 own)))
      (format "You cannot change the power level of %s: their power level is not lower than yours"
              (neoment-member-label target room-id)))
     ((and level (> level own))
      (format "You cannot give a power level above your own (%d)" own))
     (t t))))

(defun neoment-room-can-set-required-level-p (room current new &optional levels)
  "Return t when the user may change a level required in ROOM.
Otherwise return a refusal message.  CURRENT is the level the action
requires now and NEW the level asked for, each a number or nil.  The
checks use LEVELS, parsed power levels, when non-nil, else those of
ROOM.  The user needs to be allowed to send `m.room.power_levels', and
neither CURRENT nor NEW may be above the user's own level.  A creator
user has no limit.  A nil CURRENT or NEW skips its check.  Unknown
power levels allow it."
  (let* ((levels (or levels (neoment-room-power-levels room)))
         (own (neoment--levels-member-level levels (neoment-room-creators room)
                                            (neoment-user-id)))
         (required (neoment--levels-state-level levels "m.room.power_levels")))
    (cond
     ((null levels) t)
     ((neoment--level< own required)
      (format "You need power level %d to change permissions in %s"
              required (neoment-room-display-name (neoment-room-id room))))
     ((eq own 'creator) t)
     ((and current (> current own))
      (format "You cannot change a level above your own (%d)" own))
     ((and new (> new own))
      (format "You cannot set a level above your own (%d)" own))
     (t t))))

(provide 'neoment-client)
;;; neoment-client.el ends here
