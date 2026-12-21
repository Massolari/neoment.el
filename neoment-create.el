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
;; same flow through `neoment-create--run'.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-client)
(require 'neoment-http)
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

(defun neoment-create--read-alias ()
  "Ask for the localpart of the room address and return it.
A leading `#' is dropped; a blank answer, or one with `:' or
whitespace, is asked again."
  (let ((prompt "Address: #")
        alias)
    (while (let ((answer (string-trim (read-string prompt))))
             (setq alias (string-trim (string-remove-prefix "#" answer)))
             (or (string-empty-p alias)
                 (string-match-p "[:[:space:]]" alias)))
      (setq prompt "Address (no spaces or ':'): #"))
    alias))

(defun neoment-create--invite-candidates ()
  "Return the user ids of the members of the joined rooms, without the user."
  (let ((me (neoment-user-id))
        (ids nil))
    (dolist (room (neoment-rooms))
      (dolist (id (neoment-room-members-list room))
        (unless (equal id me)
          (push id ids))))
    (sort (delete-dups ids) #'string<)))

(defun neoment-create--read-invite ()
  "Ask for the users to invite and return their ids.
Entries are trimmed; duplicates and the user's own id are dropped.  An
entry that is not a user id is reported and the question asked again."
  (let ((candidates (neoment-create--invite-candidates))
        (me (neoment-user-id))
        (result 'ask))
    (while (eq result 'ask)
      (let* ((entries (delete-dups
                       (seq-remove
                        (lambda (entry) (or (string-empty-p entry) (equal entry me)))
                        (mapcar #'string-trim
                                (completing-read-multiple
                                 "Invite (comma-separated user ids, empty to skip): "
                                 candidates)))))
             (invalid (seq-find (lambda (entry)
                                  (not (string-match-p neoment-create--user-id-regexp entry)))
                                entries)))
        (if invalid
            (neoment-notify--error (concat "Not a user id: " invalid))
          (setq result entries))))
    result))

(defun neoment-create--read-answers (space-p)
  "Ask the questions of a new room and return the answers.
The answers are a plist with :name, :topic, :join (`invite', `public'
or `space'), :alias and :publish (public rooms only) and :invite (a
list of user ids).  The `space' choice is offered only when SPACE-P is
non-nil."
  (let* ((name (neoment-create--read-name))
         (topic (string-trim (read-string "Topic (empty to skip): ")))
         (join (neoment-create--read-join name space-p))
         (alias (and (eq join 'public) (neoment-create--read-alias)))
         (publish (and (eq join 'public)
                       (y-or-n-p (format "Publish %s in the room directory of %s? "
                                         name (neoment-api-server-name)))))
         (invite (neoment-create--read-invite)))
    (list :name name :topic topic :join join :alias alias
          :publish publish :invite invite)))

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
                                          (room_id . ,space-id))])))))))))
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

(defun neoment-create--version-number (version)
  "Return VERSION as a number when it is a numeric version string, else nil."
  (let ((name (if (symbolp version) (symbol-name version) version)))
    (and (stringp name)
         (string-match-p "\\`[0-9]+\\'" name)
         (string-to-number name))))

(defun neoment-create--restricted-version (capabilities)
  "Return the room version to use for a room restricted to space members.
CAPABILITIES is the parsed `capabilities' object of the server.
Return `:default' when the default version is 8 or more, else the
highest numeric stable version of 8 or more (a string), or nil when
there is none."
  (let* ((versions (alist-get 'm.room_versions capabilities))
         (default (neoment-create--version-number (alist-get 'default versions))))
    (if (and default (>= default 8))
        :default
      (let ((best nil))
        (dolist (pair (alist-get 'available versions))
          (let ((number (neoment-create--version-number (car pair))))
            (when (and number (>= number 8)
                       (equal (cdr pair) "stable")
                       (or (null best) (> number (car best))))
              (setq best (cons number (if (symbolp (car pair))
                                          (symbol-name (car pair))
                                        (car pair)))))))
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
  (let ((answers (neoment-create--read-answers (and space-id t))))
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
                                     on-created)))))))))

;;;###autoload
(defun neoment-create-room ()
  "Create a room, asking its name, topic, who can join and whom to invite.
A public room also gets an address and may be published in the room
directory of your server.  The new room opens next to the room list."
  (interactive)
  (if (not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in")
    (neoment-create--run)))

(provide 'neoment-create)
;;; neoment-create.el ends here
