;;; neoment-room-directory.el --- Public room directory  -*- lexical-binding: t; -*-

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

;; A buffer listing the public room directory of the user's homeserver
;; or of another server (from /publicRooms), which can be searched and
;; paged through, and from which rooms can be opened, joined or knocked
;; on.  Each server has its own buffer; `S' picks the server.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'text-property-search)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-rooms)
(require 'neoment-room)
(require 'neoment-space)

(defcustom neoment-room-directory-servers '("matrix.org")
  "Servers offered by `S' in the room directory, after the user's own."
  :type '(repeat string)
  :group 'neoment)

(defvar neoment-room-directory--session-servers nil
  "Servers added with `S' during this Emacs session, in order.")

(defvar neoment-room-directory--save-offered nil
  "Servers already offered to be saved to `neoment-room-directory-servers'.")

(defvar neoment-room-directory--server-history nil
  "Minibuffer history of the directory server names.")

(defvar-local neoment-room-directory--server nil
  "Server whose directory the buffer shows; nil is the user's server.")

(defvar-local neoment-room-directory--search nil
  "Search term of the buffer, or nil for the popular rooms.")

(defvar-local neoment-room-directory--rooms nil
  "Directory entries shown in the buffer, in order.")

(defvar-local neoment-room-directory--next-batch nil
  "Page token of the next page, or nil when there is none.")

(defvar-local neoment-room-directory--loading nil
  "Non-nil while a directory request of the buffer is in flight.")

(defvar-local neoment-room-directory--failed nil
  "Non-nil when the latest first page of the buffer failed.
A string is the line shown in place of the rooms.")

(defvar-local neoment-room-directory--load 0
  "Number of the latest load of the buffer.
A response whose load number differs from it was superseded and is
dropped.")

(defvar neoment-room-directory--search-history nil
  "Minibuffer history of the directory search terms.")

(defconst neoment-room-directory--no-room "No room under the cursor"
  "Message shown when no room is on the current line.")

(defun neoment-room-directory--server-name (&optional server)
  "Return the name of SERVER, or of the user's server when nil."
  (or server (neoment-api-server-name)))

(defun neoment-room-directory-buffer-name (&optional server)
  "Return the name of the directory buffer of SERVER (nil: the user's)."
  (format "*neoment: room directory %s*"
          (neoment-room-directory--server-name server)))

;;;; Rendering

(defun neoment-room-directory--non-empty (value)
  "Return VALUE when it is a non-empty string, else nil."
  (and (stringp value) (not (string-empty-p value)) value))

(defun neoment-room-directory--alias (entry)
  "Return the non-empty canonical alias of the directory ENTRY, or nil."
  (neoment-room-directory--non-empty (alist-get 'canonical_alias entry)))

(defun neoment-room-directory--name (entry)
  "Return the name of the directory ENTRY.
It is the non-empty `name', else the alias, else the room id."
  (or (neoment-room-directory--non-empty (alist-get 'name entry))
      (neoment-room-directory--alias entry)
      (alist-get 'room_id entry)))

(defun neoment-room-directory--space-p (entry)
  "Return non-nil when the directory ENTRY is a space."
  (equal (alist-get 'room_type entry) "m.space"))

(defun neoment-room-directory--format-count (count)
  "Return the member COUNT shortened, as 999, 1.2k or 1.1M.
The decimal is truncated and a .0 decimal is dropped."
  (cl-flet ((short (n unit suffix)
              (let* ((tenths (/ n (/ unit 10)))
                     (whole (/ tenths 10))
                     (decimal (% tenths 10)))
                (if (zerop decimal)
                    (format "%d%s" whole suffix)
                  (format "%d.%d%s" whole decimal suffix)))))
    (cond ((< count 1000) (number-to-string count))
          ((< count 1000000) (short count 1000 "k"))
          (t (short count 1000000 "M")))))

(defun neoment-room-directory--label (entry)
  "Return the label of the directory ENTRY.
The alias, when there is one different from the name, comes first."
  (let ((name (neoment-room-directory--name entry))
        (alias (neoment-room-directory--alias entry)))
    (if (and alias (not (equal alias name)))
        (concat (propertize alias 'face 'neoment-comment) "  " name)
      name)))

(defun neoment-room-directory--markers (entry)
  "Return the markers of the directory ENTRY, a string.
They are [joined], [invited], [space] and [knock], in that order,
separated by spaces; the empty string when none applies."
  (let ((id (alist-get 'room_id entry)))
    (string-join
     (mapcar (lambda (marker) (propertize marker 'face 'neoment-room-space))
             (delq nil
                   (list (and (neoment-room-is-member-p id) "[joined]")
                         (and (neoment-has-invited-room id) "[invited]")
                         (and (neoment-room-directory--space-p entry) "[space]")
                         (and (member (alist-get 'join_rule entry)
                                      '("knock" "knock_restricted"))
                              "[knock]"))))
     " ")))

(defun neoment-room-directory--room-line (entry label-width markers-width width)
  "Return the line of the directory ENTRY.
The label is padded or truncated to LABEL-WIDTH columns and the
markers padded to MARKERS-WIDTH columns.  The first line of the topic
is truncated so the line fits WIDTH columns, and left out when fewer
than 10 columns remain for it."
  (let* ((label (truncate-string-to-width (neoment-room-directory--label entry)
                                          label-width nil ?\s "…"))
         (markers (neoment-room-directory--markers entry))
         (count (format "%6s" (neoment-room-directory--format-count
                               (or (alist-get 'num_joined_members entry) 0))))
         (prefix (concat label " "
                         (if (> markers-width 0)
                             (concat (truncate-string-to-width markers markers-width
                                                               nil ?\s)
                                     " ")
                           "")
                         count))
         (topic (neoment-room-directory--non-empty
                 (car (split-string (or (neoment-room-directory--non-empty
                                         (alist-get 'topic entry))
                                        "")
                                    "\n"))))
         (room-for-topic (- width (string-width prefix) 2)))
    (propertize
     (if (and topic (>= room-for-topic 10))
         (concat prefix "  "
                 (propertize (truncate-string-to-width topic room-for-topic nil nil "…")
                             'face 'neoment-comment))
       prefix)
     'neoment-room-directory-room entry)))

(defun neoment-room-directory-render (rooms next-batch loading failed width)
  "Return the text of a directory buffer listing ROOMS.
NEXT-BATCH is the token of the next page, LOADING non-nil while a
request is in flight and FAILED non-nil after a failed first page;
when FAILED is a string, it is the line shown in place of the rooms.
WIDTH is the number of columns lines may use.  The last line is
\"Loading…\" while loading, else \"Load more…\" when there are rooms
and a next page."
  (let* ((labels (mapcar #'neoment-room-directory--label rooms))
         (label-width (min 40 (apply #'max 0 (mapcar #'string-width labels))))
         (markers-width (apply #'max 0 (mapcar (lambda (e)
                                                 (string-width
                                                  (neoment-room-directory--markers e)))
                                               rooms)))
         (lines (cond
                 (rooms (mapcar (lambda (entry)
                                  (neoment-room-directory--room-line
                                   entry label-width markers-width width))
                                rooms))
                 (loading nil)
                 ((stringp failed) (list failed))
                 (failed (list "Could not load rooms; press g to try again"))
                 (t (list "No rooms found")))))
    (cond
     (loading (setq lines (append lines (list "Loading…"))))
     ((and rooms next-batch)
      (setq lines (append lines (list (propertize "Load more…"
                                                  'neoment-room-directory-more t))))))
    (string-join lines "\n")))

(defun neoment-room-directory--header ()
  "Return the header line of the current directory buffer."
  (format "%s — %s"
          (neoment-room-directory--server-name neoment-room-directory--server)
          (if neoment-room-directory--search
              (format "\"%s\"" neoment-room-directory--search)
            "popular rooms")))

(defun neoment-room-directory--render-buffer (&optional line)
  "Render the current directory buffer, keeping point on the same room.
When the room at point is no longer listed, point goes to LINE, or to
the same line number when LINE is nil.  The point of the window
showing the buffer is the one kept."
  (let* ((window (get-buffer-window (current-buffer) t))
         (width (if window (window-body-width window) 80)))
    (when window (goto-char (window-point window)))
    (let ((entry (get-text-property (line-beginning-position)
                                    'neoment-room-directory-room)))
      (neoment-ui-replace-text
       (neoment-room-directory-render neoment-room-directory--rooms
                                      neoment-room-directory--next-batch
                                      neoment-room-directory--loading
                                      neoment-room-directory--failed
                                      width)
       'neoment-room-directory-room
       (lambda (value) (alist-get 'room_id value))
       (and entry (alist-get 'room_id entry))
       (or line (line-number-at-pos))))
    (when window (set-window-point window (point)))))

;;;; Loads

(defun neoment-room-directory--error-message (err)
  "Return the message shown when a directory request failed with ERR."
  (if (equal (plist-get err :errcode) "M_LIMIT_EXCEEDED")
      "The server is rate limiting requests; try again later"
    (concat "Failed to load the room directory: " (neoment-http-error-message err))))

(defun neoment-room-directory--hidden-message (server)
  "Return the message shown when SERVER hides its directory."
  (format "%s does not share its room directory with other servers" server))

(defun neoment-room-directory--hidden-error-p (err)
  "Return non-nil when ERR means the server hides its directory.
A 401 for an expired or missing access token is not one."
  (and (not (member (plist-get err :errcode) '("M_UNKNOWN_TOKEN" "M_MISSING_TOKEN")))
       (or (equal (plist-get err :errcode) "M_FORBIDDEN")
           (memq (plist-get err :status) '(401 403 404)))))

(defun neoment-room-directory--show-hidden ()
  "Show that the server of the current directory buffer hides its directory."
  (let ((text (neoment-room-directory--hidden-message neoment-room-directory--server)))
    (setq neoment-room-directory--rooms nil
          neoment-room-directory--next-batch nil
          neoment-room-directory--failed text)
    (neoment-room-directory--render-buffer 1)
    (neoment-notify--error text)))

(defun neoment-room-directory--maybe-offer-save (server)
  "Offer once to save SERVER to `neoment-room-directory-servers'.
Only a server of the session list not already in the option is
offered, and only once per Emacs session.  The question is asked from
the command loop; quitting it counts as no.  A failure to save is
shown as an error notification."
  (when (and server
             (member server neoment-room-directory--session-servers)
             (not (member server neoment-room-directory-servers))
             (not (member server neoment-room-directory--save-offered)))
    (push server neoment-room-directory--save-offered)
    (neoment--defer
     (lambda ()
       (when (condition-case nil
                 (y-or-n-p (format "Save %s to `neoment-room-directory-servers'? "
                                   server))
               ((error quit) nil))
         (condition-case err
             (customize-save-variable
              'neoment-room-directory-servers
              (append neoment-room-directory-servers (list server)))
           (error
            (neoment-notify--error
             (format "Could not save %s: %s" server (error-message-string err))))))))))

(defun neoment-room-directory--handle (buffer load result page)
  "Handle the RESULT of a directory request of BUFFER for the load LOAD.
PAGE is non-nil for a following page, whose rooms are added at the
end; otherwise the rooms are replaced.  Nothing is done when LOAD is
no longer the latest load of BUFFER, or BUFFER was killed.  For
another server's first page of the popular rooms, a forbidden or not
found error, or no rooms, shows that the server hides its directory."
  (when (neoment-ui-load-current-p buffer 'neoment-room-directory--load load)
    (with-current-buffer buffer
      (setq neoment-room-directory--loading nil)
      (let ((err (plist-get result :error))
            (other (and (not page) neoment-room-directory--server)))
        (cond
         ((and other err (null neoment-room-directory--search)
               (neoment-room-directory--hidden-error-p err))
          (neoment-room-directory--show-hidden))
         ((and other (not err) (null neoment-room-directory--search)
               (null (alist-get 'chunk (plist-get result :ok))))
          (neoment-room-directory--show-hidden))
         (err
          (unless page
            (setq neoment-room-directory--failed t
                  neoment-room-directory--rooms nil))
          (neoment-room-directory--render-buffer (unless page 1))
          (neoment-notify--error (neoment-room-directory--error-message err)))
         (t
          (let* ((response (plist-get result :ok))
                 (chunk (alist-get 'chunk response))
                 (next (alist-get 'next_batch response)))
            (setq neoment-room-directory--next-batch
                  (neoment-room-directory--non-empty next))
            (if page
                (let ((ids (mapcar (lambda (e) (alist-get 'room_id e))
                                   neoment-room-directory--rooms))
                      (new nil))
                  (dolist (entry chunk)
                    (let ((id (alist-get 'room_id entry)))
                      (unless (member id ids)
                        (push id ids)
                        (push entry new))))
                  (setq neoment-room-directory--rooms
                        (append neoment-room-directory--rooms (nreverse new))))
              (setq neoment-room-directory--rooms chunk))
            (neoment-room-directory--render-buffer (unless page 1))
            (unless page
              (neoment-room-directory--maybe-offer-save
               neoment-room-directory--server)))))))))

(defun neoment-room-directory--load-first (buffer)
  "Start a new load of BUFFER and request its first page.
The rooms listed stay, with a Loading… line, until the response."
  (with-current-buffer buffer
    (let ((load (cl-incf neoment-room-directory--load)))
      (setq neoment-room-directory--next-batch nil
            neoment-room-directory--failed nil
            neoment-room-directory--loading t)
      (neoment-room-directory--render-buffer)
      (neoment-api-public-rooms
       :server neoment-room-directory--server
       :search neoment-room-directory--search
       :callback (lambda (result)
                   (neoment-room-directory--handle buffer load result nil))))))

(defun neoment-room-directory--ensure-buffer ()
  "Signal a user error unless the current buffer is a directory buffer."
  (unless (derived-mode-p 'neoment-room-directory-mode)
    (user-error "Not in a room directory buffer")))

(defun neoment-room-directory-reload ()
  "Request the first page of the current search again."
  (interactive)
  (neoment-room-directory--ensure-buffer)
  (neoment-room-directory--load-first (current-buffer)))

(defun neoment-room-directory-search (term)
  "Search the directory for TERM; an empty TERM lists the popular rooms."
  (interactive (progn (neoment-room-directory--ensure-buffer)
                      (list (read-string "Search rooms: " nil
                                         'neoment-room-directory--search-history))))
  (neoment-room-directory--ensure-buffer)
  (let ((term (string-trim term)))
    (setq neoment-room-directory--search (and (not (string-empty-p term)) term)))
  (force-mode-line-update)
  (neoment-room-directory--load-first (current-buffer)))

(defun neoment-room-directory-load-more ()
  "Request the next page of the directory and add its rooms at the end."
  (interactive)
  (neoment-room-directory--ensure-buffer)
  (cond
   (neoment-room-directory--loading
    (neoment-notify--message "Already loading"))
   ((null neoment-room-directory--next-batch)
    (neoment-notify--message "No more rooms to load"))
   (t
    (let ((buffer (current-buffer))
          (load neoment-room-directory--load))
      (setq neoment-room-directory--loading t)
      (neoment-room-directory--render-buffer)
      (neoment-api-public-rooms
       :server neoment-room-directory--server
       :search neoment-room-directory--search
       :since neoment-room-directory--next-batch
       :callback (lambda (result)
                   (neoment-room-directory--handle buffer load result t)))))))

;;;; Actions

(defun neoment-room-directory--entry-at-point ()
  "Return the directory entry on the current line, or nil."
  (get-text-property (line-beginning-position) 'neoment-room-directory-room))

(defun neoment-room-directory--already-knocked (entry)
  "Show that the user already knocked on the room of ENTRY, if so.
Return non-nil when the message was shown."
  (let ((id (alist-get 'room_id entry)))
    (when (neoment-room-knocked-p id)
      (neoment-notify--message
       (format "You already knocked on %s; waiting for a member to accept"
               (or (neoment-room-directory--alias entry) id)))
      t)))

(defun neoment-room-directory--via ()
  "Return the servers to join or knock through from the current buffer.
It is the directory's server for another server's directory, else nil."
  (and neoment-room-directory--server (list neoment-room-directory--server)))

(defun neoment-room-directory--knock (entry &optional via)
  "Offer to knock on the room of the directory ENTRY through the servers VIA."
  (unless (neoment-room-directory--already-knocked entry)
    (when (y-or-n-p (concat "This room requires knocking." " Knock? "))
      (neoment-room--knock (or (neoment-room-directory--alias entry)
                               (alist-get 'room_id entry))
                           (read-string "Reason (optional): ")
                           via))))

(defun neoment-room-directory-enter ()
  "Open, join or knock on the room on the current line.
On the Load more… line, load the next page."
  (interactive)
  (let ((entry (neoment-room-directory--entry-at-point)))
    (cond
     ((get-text-property (line-beginning-position) 'neoment-room-directory-more)
      (neoment-room-directory-load-more))
     ((null entry)
      (neoment-notify--error neoment-room-directory--no-room))
     (t
      (let* ((id (alist-get 'room_id entry))
             (is-space (neoment-room-directory--space-p entry))
             (rule (alist-get 'join_rule entry))
             (via (neoment-room-directory--via)))
        (cond
         ((neoment-room-is-member-p id)
          (neoment-rooms-open-room id is-space))
         ((neoment-has-invited-room id)
          (neoment-rooms--handle-invite id is-space))
         ((equal rule "knock")
          (neoment-room-directory--knock entry via))
         ((and (equal rule "knock_restricted")
               (neoment-room-directory--already-knocked entry)))
         ((equal rule "knock_restricted")
          (let ((target (or (neoment-room-directory--alias entry) id)))
            (neoment-rooms-join-or-open
             id via is-space
             (lambda (err)
               (if (equal (plist-get err :errcode) "M_FORBIDDEN")
                   (neoment-room--offer-knock target err via)
                 (neoment-notify--error
                  (concat "Error joining room: " (neoment-http-error-message err))))))))
         (t (neoment-rooms-join-or-open id via is-space))))))))

;;;; Servers

(defun neoment-room-directory--validate-server (name)
  "Return NAME trimmed, or signal a user error when it is not a server name.
An empty name, a scheme, a path, whitespace inside, or a room alias
or user id (starting with # or @) is refused; host and host:port are
accepted."
  (let ((name (string-trim name)))
    (cond
     ((string-empty-p name)
      (user-error "Enter a server name, such as matrix.org"))
     ((string-search "://" name)
      (user-error "Enter the server name without a scheme, such as matrix.org"))
     ((string-search "/" name)
      (user-error "Enter the server name without a path, such as matrix.org"))
     ((string-match-p "[[:space:]]" name)
      (user-error "Enter the server name without spaces, such as matrix.org"))
     ((string-prefix-p "#" name)
      (user-error "Enter a server name, not a room alias, such as matrix.org"))
     ((string-prefix-p "@" name)
      (user-error "Enter a server name, not a user id, such as matrix.org"))
     (t name))))

(defun neoment-room-directory--server-candidates ()
  "Return the servers offered by `S', in order and without duplicates.
They are the user's server, `neoment-room-directory-servers', then
the servers added during this session."
  (delete-dups (append (list (neoment-api-server-name))
                       neoment-room-directory-servers
                       neoment-room-directory--session-servers
                       nil)))

(defun neoment-room-directory-select-server (server)
  "Show the room directory of SERVER, read with completion.
Any server name is accepted; one that is not offered is added to the
servers offered during this Emacs session.  The default, picked by
an empty answer, is the first server offered that is not the one of
the current buffer."
  (interactive
   (progn
     (neoment-room-directory--ensure-buffer)
     (let* ((candidates (neoment-room-directory--server-candidates))
            (current (neoment-room-directory--server-name
                      neoment-room-directory--server))
            (default (seq-find (lambda (c) (not (equal c current))) candidates)))
       (list (completing-read
              (format-prompt "Room directory server" default)
              (lambda (string pred action)
                (if (eq action 'metadata)
                    '(metadata (display-sort-function . identity)
                               (cycle-sort-function . identity))
                  (complete-with-action action candidates string pred)))
              nil nil nil 'neoment-room-directory--server-history default)))))
  (let ((server (neoment-room-directory--validate-server server)))
    (unless (member server (neoment-room-directory--server-candidates))
      (setq neoment-room-directory--session-servers
            (append neoment-room-directory--session-servers (list server))))
    (neoment-room-directory server)))

;;;; Details

(defconst neoment-room-directory-details-buffer-name "*neoment: room details*"
  "Name of the room details buffer.")

(define-derived-mode neoment-room-directory-details-mode special-mode
  "Neoment Room Details"
  "Major mode for the details of a room of the directory.

\\{neoment-room-directory-details-mode-map}"
  (setq-local buffer-undo-list t))

(defun neoment-room-directory--details-text (entry)
  "Return the details text of the directory ENTRY."
  (let ((none "None")
        (yes-no (lambda (value) (if (eq value t) "yes" "no")))
        (topic (neoment-room-directory--non-empty (alist-get 'topic entry)))
        (count (alist-get 'num_joined_members entry)))
    (concat
     (format "Name: %s\n" (or (neoment-room-directory--non-empty (alist-get 'name entry))
                              none))
     (format "Alias: %s\n" (or (neoment-room-directory--alias entry) none))
     (format "Room id: %s\n" (or (alist-get 'room_id entry) none))
     (format "Members: %s\n" (if (numberp count) count none))
     (format "Join rule: %s\n" (or (neoment-room-directory--non-empty
                                    (alist-get 'join_rule entry))
                                   "public"))
     (format "World readable: %s\n" (funcall yes-no (alist-get 'world_readable entry)))
     (format "Guest access: %s\n" (funcall yes-no (alist-get 'guest_can_join entry)))
     (format "Type: %s\n" (if (neoment-room-directory--space-p entry) "space" "room"))
     (if topic (concat "Topic:\n" topic "\n") (format "Topic: %s\n" none)))))

(defun neoment-room-directory-details ()
  "Show the details of the room on the current line."
  (interactive)
  (let ((entry (neoment-room-directory--entry-at-point)))
    (if (null entry)
        (neoment-notify--error neoment-room-directory--no-room)
      (let ((buffer (get-buffer-create neoment-room-directory-details-buffer-name)))
        (with-current-buffer buffer
          (neoment-room-directory-details-mode)
          (let ((inhibit-read-only t))
            (erase-buffer)
            (insert (neoment-room-directory--details-text entry)))
          (goto-char (point-min)))
        (pop-to-buffer buffer)))))

;;;; Buffer

(defvar-keymap neoment-room-directory-mode-map
  :doc "Keymap of `neoment-room-directory-mode'."
  :parent special-mode-map
  "RET" #'neoment-room-directory-enter
  "i" #'neoment-room-directory-details
  "s" #'neoment-room-directory-search
  "+" #'neoment-room-directory-load-more
  "g" #'neoment-room-directory-reload
  "S" #'neoment-room-directory-select-server
  "q" #'quit-window
  "/" #'neoment-room-directory
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "l" #'neoment-toggle-rooms-list
  "?" #'describe-mode)

(define-derived-mode neoment-room-directory-mode special-mode "Neoment Directory"
  "Major mode for the public room directory.

\\{neoment-room-directory-mode-map}"
  (setq-local buffer-undo-list t
              truncate-lines t
              revert-buffer-function (lambda (&rest _) (neoment-room-directory-reload))
              header-line-format '(:eval (neoment-room-directory--header)))
  (hl-line-mode 1))

;;;###autoload
(defun neoment-room-directory (&optional server)
  "Browse and search the public room directory of the user's server.
With SERVER, a server name, show the directory of that server
instead; each server has its own buffer.  The directory opens next to
the room list.  When its buffer exists, it is shown again as it is."
  (interactive)
  (if (not (neoment-logged-in-p))
      (progn (neoment-notify--error "Not logged in") nil)
    (when (equal server (neoment-api-server-name))
      (setq server nil))
    (let ((buffer (seq-find (lambda (b)
                              (and (eq (buffer-local-value 'major-mode b)
                                       'neoment-room-directory-mode)
                                   (equal (buffer-local-value
                                           'neoment-room-directory--server b)
                                          server)))
                            (buffer-list)))
          (created nil))
      (unless buffer
        (setq buffer (generate-new-buffer (neoment-room-directory-buffer-name server))
              created t)
        (with-current-buffer buffer
          (neoment-room-directory-mode)
          (setq neoment-room-directory--server server)))
      (select-window (neoment-rooms-target-window))
      (switch-to-buffer buffer)
      (when created
        (neoment-room-directory--load-first buffer))
      buffer)))

(provide 'neoment-room-directory)
;;; neoment-room-directory.el ends here
