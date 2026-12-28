;;; neoment-create.el --- Create rooms  -*- lexical-binding: t; -*-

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

;; Creating rooms from the minibuffer: the questions asked, the
;; `createRoom' body built from the answers, and the room version
;; chosen for rooms restricted to the members of a space.  The command
;; creating a room inside a space lives in neoment-space.el and runs the
;; same flow through `neoment-create--run'.  Rooms that are not public can
;; be encrypted.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-moderation)
(require 'neoment-notify)
(require 'neoment-rooms)

(defconst neoment-create--user-id-regexp
  "\\`@[^:[:space:]]+:[^[:space:]]+\\'"
  "Regexp matching a Matrix user id.")

;;;; Answers

(defun neoment-create--read-name ()
  "Ask for the room name until it is not blank; return it trimmed."
  (let ((prompt "Room name: ")
        name)
    (while (string-empty-p (setq name (string-trim (read-string prompt))))
      (setq prompt "Room name (required): "))
    name))

(defun neoment-create--read-join (name space-p)
  "Ask who can join the room NAME; return `invite', `public' or `space'.
The `space' choice is offered only when SPACE-P is non-nil."
  (let ((choice (read-multiple-choice
                 (format "Who can join %s?" name)
                 (append '((?i "invite only") (?p "public"))
                         (and space-p '((?s "space members")))))))
    (pcase (car choice)
      (?p 'public)
      (?s 'space)
      (_ 'invite))))

(defun neoment-create--read-encrypted (name)
  "Ask whether to encrypt the room NAME; return non-nil to encrypt it.
The default is yes when the encryption helper is installed.  Without
it, yes has to be confirmed, or the question is asked again."
  (let* ((installed (neoment-encryption-installed-p))
         (default (if installed "yes" "no"))
         encrypted)
    (while (and (setq encrypted
                      (equal (completing-read (format-prompt "Encrypt %s" default name)
                                              '("yes" "no") nil t nil nil default)
                             "yes"))
                (not installed)
                (not (y-or-n-p
                      (concat "Neoment cannot read or write in an encrypted room"
                              " without the encryption helper"
                              (and (neoment-crypto-default-program-p)
                                   " (M-x neoment-crypto-install)")
                              ". Create it encrypted anyway? ")))))
    encrypted))

(defun neoment-create--read-alias ()
  "Ask for the localpart of the room address and return it.
See `neoment-read-alias-localpart'."
  (neoment-read-alias-localpart "Address"))

(defun neoment-create--invite-candidates ()
  "Return the user ids offered by the invite question, sorted.
They are the users invite offers (see
`neoment-moderation--invite-candidates'): the joined members of the
direct chats and small joined rooms, without the user."
  (sort (mapcar #'car (neoment-moderation--invite-candidates nil)) #'string<))

(defconst neoment-create--invite-prompt
  "Invite (comma-separated user ids, empty to skip): "
  "Prompt of the invite question.")

(defun neoment-create--invite-entries (answer)
  "Return the invite entries of ANSWER, a list of strings.
Entries are trimmed; empty ones, duplicates and the user's own id are
dropped."
  (let ((me (neoment-user-id)))
    (delete-dups
     (seq-remove (lambda (entry) (or (string-empty-p entry) (equal entry me)))
                 (mapcar #'string-trim answer)))))

(defun neoment-create--invite-initial (entries)
  "Return ENTRIES as the initial input of the invite question."
  (concat (string-join entries ", ") ", "))

(defun neoment-create--read-invite (callback &optional initial prefix)
  "Ask for the users to invite, then call CALLBACK with their ids.
INITIAL is the initial input and PREFIX, when non-nil, starts the
prompt.  Entries are trimmed; duplicates and the user's own id are
dropped.  When every entry is a user id, CALLBACK is called at once.
Otherwise the first entry that is not one is searched in the user
directory (see `neoment-moderation-search-user'): the user picked
replaces it, and the question is asked again with the entries filled
in.  When nobody is found or the search fails, the question is asked
again with the entries unchanged and the message as PREFIX; a blank
answer to the results asks it again with the entries unchanged.  An
entry with nothing to search, such as a lone @, is reported the same
way without a request."
  (let* ((entries (neoment-create--invite-entries
                   (completing-read-multiple
                    (concat prefix neoment-create--invite-prompt)
                    (neoment-create--invite-candidates)
                    nil nil initial)))
         (invalid (seq-find (lambda (entry)
                              (not (string-match-p neoment-create--user-id-regexp entry)))
                            entries)))
    (if (null invalid)
        (funcall callback entries)
      (let ((again (neoment-create--invite-initial entries))
            (term (neoment-moderation--search-term invalid)))
        (if (null term)
            (neoment-create--read-invite
             callback again (format "Not a user id: %s. " invalid))
          (neoment-moderation-search-user
           term "Invite"
           (lambda (id) (member id entries))
           (lambda (id)
             (neoment-create--read-invite
              callback
              (neoment-create--invite-initial
               (mapcar (lambda (entry) (if (equal entry invalid) id entry))
                       entries))))
           (lambda (message)
             (neoment-create--read-invite callback again (concat message ". ")))
           (lambda ()
             (neoment-create--read-invite callback again))))))))

(defun neoment-create--read-answers (space-p callback)
  "Ask the questions of a new room, then call CALLBACK with the answers.
The answers are a plist with :name, :topic, :join (`invite', `public'
or `space'), :encrypted (nil for a public room, which is not asked
about), :alias and :publish (public rooms only) and :invite (a list of
user ids).  The `space' choice is offered only when SPACE-P is
non-nil.  When no invitee needs a user directory search, CALLBACK is
called before this function returns."
  (let* ((name (neoment-create--read-name))
         (topic (string-trim (read-string "Topic (empty to skip): ")))
         (join (neoment-create--read-join name space-p))
         (encrypted (and (not (eq join 'public))
                         (neoment-create--read-encrypted name)))
         (alias (and (eq join 'public) (neoment-create--read-alias)))
         (publish (and (eq join 'public)
                       (y-or-n-p (format "Publish %s in the room directory of %s? "
                                         name (neoment-api-server-name))))))
    (neoment-create--read-invite
     (lambda (invite)
       (funcall callback
                (list :name name :topic topic :join join :encrypted encrypted
                      :alias alias :publish publish :invite invite))))))

;;;; Request body

(defun neoment-create--room-body (answers space-id room-version)
  "Return the `createRoom' body of the room described by ANSWERS.
ANSWERS is a plist as returned by `neoment-create--read-answers'.
SPACE-ID, when non-nil, is the space the room is created in.
ROOM-VERSION, when a string, is sent as the room version."
  (let* ((join (plist-get answers :join))
         (topic (plist-get answers :topic))
         (invite (plist-get answers :invite))
         (server (neoment-api-server-name))
         (state
          (append
           (and space-id
                `(((type . "m.space.parent")
                   (state_key . ,space-id)
                   (content . ((via . [,server]) (canonical . t))))))
           (and space-id (eq join 'space)
                `(((type . "m.room.join_rules")
                   (state_key . "")
                   (content . ((join_rule . "restricted")
                               (allow . [((type . "m.room_membership")
                                          (room_id . ,space-id))]))))))
           (and (plist-get answers :encrypted)
                (list neoment-api-encryption-event)))))
    (append
     `((name . ,(plist-get answers :name)))
     (and topic (not (string-blank-p topic))
          `((topic . ,(string-trim topic))))
     `((preset . ,(if (eq join 'public) "public_chat" "private_chat")))
     (and (eq join 'public)
          `((room_alias_name . ,(plist-get answers :alias))))
     (and (eq join 'public) (plist-get answers :publish)
          '((visibility . "public")))
     (and invite `((invite . ,(vconcat invite))))
     (and state `((initial_state . ,(vconcat state))))
     (and (stringp room-version) `((room_version . ,room-version))))))

;;;; Room version

(defun neoment-create--restricted-version (capabilities)
  "Return the room version to use for a room restricted to space members.
CAPABILITIES is the parsed `capabilities' object of the server.
Return `:default' when the default version is 8 or more, else the
highest numeric stable version of 8 or more (a string), or nil when
there is none."
  (let* ((versions (neoment-room-versions-from-capabilities capabilities))
         ;; The default is read on its own, so that a server listing no
         ;; available version but a default of 8 or more still works.
         (default (neoment-room-version-number
                   (alist-get 'default (and (consp capabilities)
                                            (alist-get 'm.room_versions capabilities))))))
    (if (and default (>= default 8))
        :default
      (let ((best nil))
        (dolist (pair (plist-get versions :available))
          (let ((number (neoment-room-version-number (car pair))))
            (when (and number (>= number 8)
                       (equal (cdr pair) "stable")
                       (or (null best) (> number (car best))))
              (setq best (cons number (car pair))))))
        (cdr best)))))

;;;; Creating

(defun neoment-create--send (answers space-id room-version on-created)
  "Create the room of ANSWERS in SPACE-ID with ROOM-VERSION.
See `neoment-create--room-body'.  On success call ON-CREATED with the
room id and name when non-nil, else show the result and open the room."
  (let ((name (plist-get answers :name)))
    (neoment-notify--message (format "Creating room %s..." name))
    (neoment-api-create-room
     (neoment-create--room-body answers space-id room-version)
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (neoment-notify--error
            (concat "Failed to create room: " (neoment-http-error-message err)))
         (let ((room-id (plist-get result :ok)))
           (if on-created
               (funcall on-created room-id name)
             (neoment-notify--message (concat "Created room " name))
             (neoment-rooms-open-room-when-free room-id nil name))))))))

(cl-defun neoment-create--run (&key space-id on-created)
  "Ask the questions of a new room and create it.
SPACE-ID, when non-nil, is the space the room is created in: the
`space members' choice is offered and the room names the space as its
parent.  ON-CREATED, when non-nil, is called with the new room id and
name instead of showing the result and opening the room."
  (neoment-create--read-answers
   (and space-id t)
   (lambda (answers)
     (if (not (eq (plist-get answers :join) 'space))
         (neoment-create--send answers space-id nil on-created)
       (neoment-api-capabilities
        (lambda (result)
          (if-let* ((err (plist-get result :error)))
              (neoment-notify--error
               (concat "Failed to create room: " (neoment-http-error-message err)))
            (let ((version (neoment-create--restricted-version (plist-get result :ok))))
              (if (null version)
                  (neoment-notify--error
                   "The server does not support rooms restricted to space members")
                (neoment-create--send answers space-id
                                      (and (stringp version) version)
                                      on-created))))))))))

;;;###autoload
(defun neoment-create-room ()
  "Create a room, asking its name, topic, who can join and whom to invite.
A public room also gets an address and may be published in the room
directory of your server.  For any other room you are asked whether to
encrypt it, by default when the encryption helper is installed.  The new
room opens next to the room list."
  (interactive)
  (if (not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in")
    (neoment-create--run)))

(provide 'neoment-create)
;;; neoment-create.el ends here
