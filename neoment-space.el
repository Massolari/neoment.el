;;; neoment-space.el --- Space buffers  -*- lexical-binding: t; -*-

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

;; A buffer showing the hierarchy of a space (from /hierarchy), from
;; which rooms can be joined and opened.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-media)
(require 'neoment-notify)
(require 'neoment-rooms)

(defvar-local neoment-space--id nil
  "Id of the space shown in the current buffer.")

(defvar-local neoment-space--hierarchy nil
  "The rooms of the last fetched hierarchy.")

(defvar-local neoment-space--avatar nil
  "Avatar URL of the space chosen by the latest render, or nil.")

(defvar-local neoment-space--avatar-file nil
  "Local file of the avatar image last shown in the buffer.")

(defvar-local neoment-space--avatar-zoomed nil
  "Non-nil when the avatar is shown at window size.")

;;;; Rendering

(defun neoment-space--room-line (room level)
  "Return the line of the hierarchy ROOM at indentation LEVEL."
  (let* ((id (alist-get 'room_id room))
         (is-space (equal (alist-get 'room_type room) "m.space"))
         (icon (neoment-icon (if is-space 'space 'room)))
         (name (let ((n (alist-get 'name room)))
                 (cond ((and (stringp n) (not (string-empty-p n))) n)
                       ((neoment-has-room id) (neoment-room-display-name id))
                       (t "(No Name)"))))
         (topic (alist-get 'topic room))
         (head (concat (make-string (* 2 level) ?\s) icon "  "))
         (title (format "%s (%d members)" name (or (alist-get 'num_joined_members room) 0)))
         (joined (and (neoment-room-is-member-p id)
                      (concat (neoment-faces-bubble "Joined") " "))))
    (when is-space
      (setq head (propertize head 'face 'neoment-section-title)
            title (propertize title 'face 'neoment-section-title)))
    (concat head (or joined "") title
            (if (and (stringp topic) (not (string-empty-p topic)))
                (propertize (concat " - " (replace-regexp-in-string "\n\\(?:.\\|\n\\)*" "..." topic))
                            'face 'neoment-comment)
              ""))))

(defun neoment-space--tree (space-id rooms)
  "Return the tree lines of SPACE-ID from the hierarchy ROOMS.
Each line carries the `neoment-space-item' property."
  (let ((seen (make-hash-table :test 'equal))
        (lines nil))
    (cl-labels
        ((find (id) (seq-find (lambda (r) (equal (alist-get 'room_id r) id)) rooms))
         (add (room level via)
           (let ((id (alist-get 'room_id room)))
             (unless (gethash id seen)
               (puthash id t seen)
               (push (propertize (neoment-space--room-line room level)
                                 'neoment-space-item
                                 (list :room-id id :via via
                                       :is-space (equal (alist-get 'room_type room) "m.space")))
                     lines)
               (dolist (child (alist-get 'children_state room))
                 (let ((child-room (find (alist-get 'state_key child))))
                   (when child-room
                     (add child-room (1+ level)
                          (neoment-json-get child 'content 'via)))))))))
      (let ((root (or (find space-id) (car rooms))))
        (when root (add root 0 nil))))
    (nreverse lines)))

(defun neoment-space-render (space-id rooms)
  "Return the text of the space buffer of SPACE-ID with hierarchy ROOMS."
  (let* ((space (neoment-has-room space-id))
         (topic (and space (neoment-room-topic space)))
         (topic-lines (and topic (seq-filter (lambda (l) (string-match-p "[^[:space:]]" l))
                                             (split-string topic "\n"))))
         (tree (neoment-space--tree space-id rooms)))
    (concat
     (propertize (neoment-room-display-name space-id) 'face 'neoment-rooms-title) "\n"
     "\n"
     (propertize "Topic:" 'face 'bold) "\n"
     (if topic-lines (mapconcat #'identity topic-lines "\n") "No topic") "\n"
     "\n"
     (propertize "Rooms:" 'face 'bold) "\n"
     (if (cdr tree)
         (mapconcat #'identity tree "\n")
       (concat (or (car tree) "") (if tree "\n" "") "  No rooms in this space")))))

;;;; Avatar

(defun neoment-space--avatar-url (space-id rooms)
  "Return the avatar URL of SPACE-ID from the hierarchy ROOMS, or nil.
The first `mxc://' URL among the root entry's `avatar_url' and the
avatar of the locally known space room is used, so a root URL that is
not `mxc://' does not hide a valid local one."
  (let* ((root (or (seq-find (lambda (r) (equal (alist-get 'room_id r) space-id)) rooms)
                   (car rooms)))
         (space (neoment-has-room space-id)))
    (seq-find #'neoment-events-mxc-p
              (list (alist-get 'avatar_url root)
                    (and space (neoment-room-avatar-url space))))))

(defun neoment-space--avatar-pos ()
  "Return the position of the avatar shown in the buffer, or nil.
The avatar line is two characters, an image-displaying space and a
newline; only the first one carries the `neoment-space-avatar'
property, so the result is the start of the avatar line."
  (text-property-any (point-min) (point-max) 'neoment-space-avatar t))

(defun neoment-space--avatar-image (file zoomed)
  "Return the image of FILE at the 16x8 size, or at window size if ZOOMED.
The window size is used only when the buffer is shown in a window.
Return nil when FILE cannot be made into an image."
  (let* ((window (get-buffer-window (current-buffer)))
         (zoomed (and window zoomed)))
    (ignore-errors
      (create-image file nil nil
                    :max-width (if zoomed
                                   (window-body-width window t)
                                 (* 16 (frame-char-width)))
                    :max-height (if zoomed
                                    (window-body-height window t)
                                  (* 8 (frame-char-height)))))))

(defun neoment-space--show-avatar (mxc file)
  "Show the avatar FILE of MXC on the line after the space name.
Do nothing when MXC is no longer the avatar of the buffer, when an
avatar is already shown, or when FILE cannot be made into an image."
  (when (and (equal mxc neoment-space--avatar)
             (not (neoment-space--avatar-pos)))
    (let ((image (neoment-space--avatar-image file neoment-space--avatar-zoomed)))
      (when image
        (setq neoment-space--avatar-file file)
        (let ((inhibit-read-only t))
          (save-excursion
            (goto-char (point-min))
            (forward-line 1)
            ;; Before markers, so a point at the start of the line
            ;; stays on the line it was on.
            (insert-before-markers
             (propertize " " 'display image 'neoment-space-avatar t) "\n")))))))

(defun neoment-space--fetch-avatar (buffer)
  "Download the avatar of the space in BUFFER and show it.
Only `mxc://' avatars are downloaded, and only when BUFFER is shown in
a window of a graphical frame."
  (let ((mxc (buffer-local-value 'neoment-space--avatar buffer))
        (window (get-buffer-window buffer)))
    (when (and window (display-graphic-p (window-frame window))
               (neoment-events-mxc-p mxc))
      (neoment-media-image-file
       mxc (lambda (result)
             (when (and (plist-get result :ok) (buffer-live-p buffer))
               (with-current-buffer buffer
                 (neoment-space--show-avatar mxc (plist-get result :ok)))))))))

;;;; Buffer

(defvar-keymap neoment-space-mode-map
  :doc "Keymap of `neoment-space-mode'."
  :parent special-mode-map
  "RET" #'neoment-space-enter
  "q" #'neoment-space-quit
  "g" #'revert-buffer
  "o" #'neoment-space-open-avatar
  "z" #'neoment-space-toggle-avatar-zoom
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "l" #'neoment-toggle-rooms-list
  "?" #'describe-mode)

(define-derived-mode neoment-space-mode special-mode "Neoment Space"
  "Major mode for Neoment space buffers.

\\{neoment-space-mode-map}"
  (setq-local buffer-undo-list t
              revert-buffer-function (lambda (&rest _) (neoment-space-reload)))
  (hl-line-mode 1))

(defun neoment-space--insert (text)
  "Replace the buffer text with TEXT, keeping the line of point.
An avatar line above the line of point is not counted, since TEXT
has none."
  (let* ((avatar-pos (neoment-space--avatar-pos))
         (line (- (line-number-at-pos)
                  (if (and avatar-pos (< avatar-pos (line-beginning-position))) 1 0)))
        (inhibit-read-only t)
        (neoment--bubble-edges (neoment-faces-bubble-edges)))
    (erase-buffer)
    (insert text)
    (goto-char (point-min))
    (forward-line (1- line))))

(defun neoment-space-reload ()
  "Fetch the hierarchy of the current space again and render it."
  (interactive)
  (let ((buffer (current-buffer))
        (space-id neoment-space--id))
    (neoment-api-request
     'get (format "/_matrix/client/v1/rooms/%s/hierarchy" (neoment-api-encode space-id))
     :callback
     (lambda (result)
       (if (plist-get result :error)
           (neoment-notify--error
            (concat "Failed to fetch space hierarchy: "
                    (neoment-http-error-message (plist-get result :error))))
         (when (buffer-live-p buffer)
           (with-current-buffer buffer
             (setq neoment-space--hierarchy (alist-get 'rooms (plist-get result :ok)))
             (let ((neoment--bubble-edges (neoment-faces-bubble-edges)))
               (neoment-space--insert
                (neoment-space-render space-id neoment-space--hierarchy)))
             (setq neoment-space--avatar
                   (neoment-space--avatar-url space-id neoment-space--hierarchy))
             (neoment-space--fetch-avatar buffer))))))))

(defun neoment-space-buffer-name (space-id)
  "Return the buffer name of SPACE-ID."
  (format "*neoment-space: %s*" (neoment-room-display-name space-id)))

(defun neoment-space-open (space-id)
  "Show the hierarchy of SPACE-ID."
  (let ((buffer (seq-find (lambda (b)
                            (and (eq (buffer-local-value 'major-mode b) 'neoment-space-mode)
                                 (equal (buffer-local-value 'neoment-space--id b) space-id)))
                          (buffer-list))))
    (unless buffer
      (setq buffer (generate-new-buffer (neoment-space-buffer-name space-id)))
      (with-current-buffer buffer
        (neoment-space-mode)
        (setq neoment-space--id space-id)
        (let ((inhibit-read-only t)) (insert "Loading space..."))))
    (switch-to-buffer buffer)
    (neoment-space-reload)
    buffer))

(defun neoment-space-enter ()
  "Open, or offer to join, the room or space on the current line."
  (interactive)
  (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
    (if (null item)
        (neoment-notify--error "No room or space under the cursor")
      (let ((id (plist-get item :room-id)))
        (cond
         ((not (neoment-room-is-member-p id))
          (when (eq (car (read-multiple-choice "Do you want to join this room?"
                                               '((?j "Join") (?c "Cancel"))))
                    ?j)
            (neoment-api-join
             id (plist-get item :via)
             (lambda (result)
               (if (plist-get result :error)
                   (neoment-notify--error
                    (concat "Error joining room: "
                            (neoment-http-error-message (plist-get result :error))))
                 (neoment-rooms-open-room (or (plist-get result :ok) id)))))))
         ((or (plist-get item :is-space) (neoment-room-is-space id))
          (neoment-space-open id))
         (t (neoment-rooms-open-room id)))))))

(defun neoment-space-open-avatar ()
  "Open the space avatar with the attachment handler."
  (interactive)
  (let ((avatar neoment-space--avatar))
    (if (not (neoment-events-mxc-p avatar))
        (neoment-notify--message "No avatar image to open")
      (let ((name (concat (neoment-media-sanitize (neoment-room-display-name neoment-space--id))
                          ".png")))
        (neoment-media-download
         avatar name
         (lambda (result)
           (if (plist-get result :error)
               (neoment-notify--error
                (concat "Error fetching attachment: "
                        (neoment-http-error-message (plist-get result :error))))
             (funcall neoment-on-open-attachment-function (plist-get result :ok)
                      (list :type 'image :mimetype "image/png"
                            :url (neoment-events-mxc-to-url avatar) :mxc-url avatar
                            :filename name :origin 'avatar)))))))))

(defun neoment-space-toggle-avatar-zoom ()
  "Toggle the space avatar between 16x8 and the window size."
  (interactive)
  (let ((pos (neoment-space--avatar-pos)))
    (if (not pos)
        (neoment-notify--message "No avatar image to zoom")
      (let* ((zoomed (not neoment-space--avatar-zoomed))
             (image (neoment-space--avatar-image neoment-space--avatar-file zoomed)))
        (if (not image)
            (neoment-notify--message "Cannot zoom the avatar image")
          (setq neoment-space--avatar-zoomed zoomed)
          ;; Swap the image in place, so point does not move.
          (let ((inhibit-read-only t))
            (put-text-property pos (1+ pos) 'display image)))))))

(defun neoment-space-quit ()
  "Kill the space buffer."
  (interactive)
  (kill-buffer (current-buffer)))

(provide 'neoment-space)
;;; neoment-space.el ends here
