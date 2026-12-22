;;; neoment-profile.el --- The logged-in user's profile  -*- lexical-binding: t; -*-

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

;; Viewing and changing the logged-in user's global Matrix profile:
;; the display name and the avatar.  `neoment-profile' opens a buffer
;; showing them; `neoment-profile-set-display-name',
;; `neoment-profile-set-avatar' and `neoment-profile-remove-avatar'
;; change them with or without that buffer.  Every command acts on the
;; logged-in user, wherever point is.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'image-file)
(require 'transient)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-notify)
(require 'neoment-media)
(require 'neoment-rooms)
(require 'neoment-moderation)
(require 'neoment-room-info)

(defconst neoment-profile-buffer-name "*neoment-profile*"
  "Name of the profile buffer.")

;;;; State

(defvar neoment-profile--state nil
  "The last fetched profile of the logged-in user, a plist.
:displayname and :avatar-url are strings or nil, :loaded is non-nil
once a fetch succeeded, :failed is non-nil when the last fetch failed
before anything was loaded.  Nil when nothing was fetched.")

(defun neoment-profile--clear-state ()
  "Forget the fetched profile and re-render the profile buffer, if open.
After a client reset the buffer shows `Not logged in' instead of the
previous account."
  (setq neoment-profile--state nil)
  (neoment-profile--refresh-buffer))

(add-hook 'neoment-client-reset-hook #'neoment-profile--clear-state)

(defun neoment-profile--get (key)
  "Return KEY of the fetched profile."
  (plist-get neoment-profile--state key))

(defun neoment-profile--put (key value)
  "Set KEY of the fetched profile to VALUE."
  (setq neoment-profile--state (plist-put neoment-profile--state key value)))

(defun neoment-profile--string (value)
  "Return VALUE when it is a non-empty string, else nil."
  (and (stringp value) (not (string-empty-p value)) value))

(defun neoment-profile--path (&optional field)
  "Return the profile path of the logged-in user, or of its FIELD."
  (concat "/_matrix/client/v3/profile/" (neoment-api-encode (neoment-user-id))
          (if field (concat "/" field) "")))

;;;; Requests

(defun neoment-profile--fetch (&optional callback error-prefix)
  "Fetch the profile of the logged-in user, then re-render the buffer.
On success, CALLBACK is called with no arguments.  On failure the
previous profile is kept and the error is shown after ERROR-PREFIX,
`Error loading profile: ' by default."
  (let ((client neoment--client))
    (neoment-api-request
     'get (neoment-profile--path)
     :callback
     (lambda (result)
       (when (eq client neoment--client)
         (if-let* ((err (plist-get result :error)))
             (progn
               (unless (neoment-profile--get :loaded)
                 (neoment-profile--put :failed t))
               (neoment-notify--error (concat (or error-prefix "Error loading profile: ")
                                              (neoment-http-error-message err)))
               (neoment-profile--refresh-buffer))
           (let ((data (plist-get result :ok)))
             (setq neoment-profile--state
                   (list :displayname (neoment-profile--string
                                       (neoment-json-get data 'displayname))
                         :avatar-url (neoment-profile--string
                                      (neoment-json-get data 'avatar_url))
                         :loaded t))
             (neoment-profile--refresh-buffer)
             (when callback (funcall callback)))))))))

(defun neoment-profile--put-field (field value on-success error-prefix)
  "PUT VALUE as the profile FIELD (a string) of the logged-in user.
ON-SUCCESS is called with no arguments when the server accepts it;
otherwise ERROR-PREFIX followed by the error is shown.  A response that
arrives after a client reset is ignored."
  (let ((client neoment--client))
    (neoment-api-request
     'put (neoment-profile--path field)
     :json (list (cons (intern field) value))
     :callback
     (lambda (result)
       (when (eq client neoment--client)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error (concat error-prefix
                                            (neoment-http-error-message err)))
           (funcall on-success)))))))

(defun neoment-profile--set-display-name (input)
  "Set the display name to INPUT, trimmed; an empty INPUT removes it."
  (let* ((name (string-trim input))
         (old (neoment-profile--get :displayname))
         (current (or old "")))
    (cond
     ((equal name current)
      (neoment-notify--message "Display name unchanged"))
     ((and (string-empty-p name)
           (not (y-or-n-p "Remove your display name? ")))
      (neoment-notify--message "Operation canceled"))
     (t
      (neoment-profile--put-field
       "displayname" name
       (lambda ()
         (let ((new (neoment-profile--string name)))
           (neoment-profile--put :displayname new)
           (neoment-apply-own-display-name new old)
           (neoment-notify--message (if new
                                        (concat "Display name set to " new)
                                      "Display name removed"))
           (neoment-profile--refresh-buffer)))
       "Error setting display name: ")))))

(defun neoment-profile--image-candidate-p (file)
  "Return non-nil when FILE is a directory or looks like an image file."
  (or (file-directory-p file)
      (string-match-p (image-file-name-regexp) file)))

(defun neoment-profile--set-avatar (file)
  "Upload the image FILE and make it the avatar."
  (let ((file (expand-file-name file)))
    (cond
     ((not (file-regular-p file))
      (neoment-notify--error (concat "File does not exist: " file)))
     ((not (string-prefix-p "image/" (neoment-media-mimetype file)))
      (neoment-notify--error (concat "Not an image file: " file)))
     (t
      (let ((client neoment--client))
        (neoment-media-upload
         file
         (lambda (result)
           (when (eq client neoment--client)
             (if-let* ((err (plist-get result :error)))
                 (neoment-notify--error (concat "Error uploading avatar: "
                                                (neoment-http-error-message err)))
               (let ((mxc (plist-get (plist-get result :ok) :url)))
                 (neoment-profile--put-field
                  "avatar_url" mxc
                  (lambda ()
                    (neoment-profile--put :avatar-url mxc)
                    (neoment-notify--message "Avatar updated")
                    (neoment-profile--refresh-buffer))
                  "Error setting avatar: ")))))))))))

(defun neoment-profile--remove-avatar ()
  "Remove the avatar after confirmation."
  (cond
   ((not (neoment-profile--get :avatar-url))
    (neoment-notify--message "No avatar to remove"))
   ((not (y-or-n-p "Remove your avatar? "))
    (neoment-notify--message "Operation canceled"))
   (t
    (neoment-profile--put-field
     "avatar_url" ""
     (lambda ()
       (neoment-profile--put :avatar-url nil)
       (neoment-notify--message "Avatar removed")
       (neoment-profile--refresh-buffer))
     "Error removing avatar: "))))

(defun neoment-profile--with-profile (function)
  "Call FUNCTION once the profile is loaded.
When not logged in, show `Not logged in' instead.  When the profile was
not fetched yet, it is fetched first and FUNCTION runs from the command
loop afterwards, unless the client was reset meanwhile."
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((neoment-profile--get :loaded) (funcall function))
   (t (let ((client neoment--client))
        (neoment-profile--fetch
         (lambda ()
           (neoment--defer
            (lambda ()
              (when (eq client neoment--client)
                (funcall function))))))))))

;;;; Commands

;;;###autoload
(defun neoment-profile-set-display-name ()
  "Set the display name of the logged-in user.
The prompt starts with the current name; an empty name removes it after
confirmation."
  (interactive)
  (neoment-profile--with-profile
   (lambda ()
     (neoment-profile--set-display-name
      (read-string "Display name: " (neoment-profile--get :displayname))))))

;;;###autoload
(defun neoment-profile-set-avatar ()
  "Set the avatar of the logged-in user from an image file."
  (interactive)
  (neoment-profile--with-profile
   (lambda ()
     (neoment-profile--set-avatar
      (read-file-name "Avatar image: " nil nil t nil
                      #'neoment-profile--image-candidate-p)))))

;;;###autoload
(defun neoment-profile-remove-avatar ()
  "Remove the avatar of the logged-in user, after confirmation."
  (interactive)
  (neoment-profile--with-profile #'neoment-profile--remove-avatar))

;;;; Room profile

;; The user's display name and avatar in one room: the `displayname'
;; and `avatar_url' of the user's own `m.room.member' state event there.

(defun neoment-profile--room-target ()
  "Return the joined room id of the current room or room info buffer.
Outside those buffers signal `Not in a room buffer'.  Without a session
show `Not logged in', and in an invited or previewed room `Only
available in joined rooms'; both return nil."
  (unless (and (memq major-mode '(neoment-room-mode neoment-room-info-mode))
               neoment--room-id)
    (user-error "Not in a room buffer"))
  (cond
   ((not (neoment-logged-in-p))
    (neoment-notify--error "Not logged in")
    nil)
   ((neoment-moderation--ensure-joined neoment--room-id)
    neoment--room-id)))

(defun neoment-profile--member-path (room-id)
  "Return the path of the logged-in user's member state in ROOM-ID."
  (format "/_matrix/client/v3/rooms/%s/state/m.room.member/%s"
          (neoment-api-encode room-id) (neoment-api-encode (neoment-user-id))))

(defun neoment-profile--merge-member (content key value)
  "Return the member CONTENT alist with KEY set to VALUE.
A nil VALUE removes KEY.  Keys whose value is nil (a decoded JSON null
or empty array) are dropped, as they would be sent as objects; every
other key, `membership' included, is kept."
  (let ((merged (seq-remove (lambda (entry) (null (cdr entry)))
                            (copy-alist (and (consp content) content)))))
    (setf (alist-get key merged nil 'remove) value)
    merged))

(defun neoment-profile--fetch-member (room-id error-prefix callback)
  "Fetch the logged-in user's member event content in ROOM-ID.
CALLBACK is called with the content alist when its `membership' is
`join'.  A missing event or another membership (the user left or was
removed meanwhile) shows ERROR-PREFIX followed by `you are not joined',
so that nothing is sent that would join the room again.  Other errors
are shown after ERROR-PREFIX.  A response that arrives after a client
reset is ignored."
  (let ((client neoment--client))
    (neoment-api-request
     'get (neoment-profile--member-path room-id)
     :callback
     (lambda (result)
       (when (eq client neoment--client)
         (let ((err (plist-get result :error))
               (content (plist-get result :ok)))
           (cond
            ((or (and err (equal (plist-get err :errcode) "M_NOT_FOUND"))
                 (and (not err)
                      (not (equal (neoment-json-get content 'membership) "join"))))
             (neoment-notify--error (concat error-prefix "you are not joined")))
            (err
             (neoment-notify--error (concat error-prefix
                                            (neoment-http-error-message err))))
            (t (funcall callback content)))))))))

(defun neoment-profile--put-member (room-id content key value error-prefix
                                            on-success)
  "Send CONTENT with KEY set to VALUE as the user's member event in ROOM-ID.
A nil VALUE removes KEY, see `neoment-profile--merge-member'.
ON-SUCCESS is called with no arguments when the server accepts it;
otherwise ERROR-PREFIX followed by the error is shown.  A response that
arrives after a client reset is ignored."
  (let ((client neoment--client))
    (neoment-api-request
     'put (neoment-profile--member-path room-id)
     :json (neoment-profile--merge-member content key value)
     :callback
     (lambda (result)
       (when (eq client neoment--client)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error (concat error-prefix
                                            (neoment-http-error-message err)))
           (funcall on-success)))))))

(defun neoment-profile--update-member (room-id key value error-prefix on-success)
  "Set KEY of the user's member event in ROOM-ID to VALUE (nil removes it).
The current event is fetched first and sent back with only KEY changed.
ON-SUCCESS is called with no arguments once the server accepts it;
errors are shown after ERROR-PREFIX."
  (neoment-profile--fetch-member
   room-id error-prefix
   (lambda (content)
     (neoment-profile--put-member room-id content key value error-prefix
                                  on-success))))

(defun neoment-profile--name-error (room-id)
  "Return the prefix of room display name errors in ROOM-ID."
  (format "Error setting display name in %s: " (neoment-room-display-name room-id)))

(defun neoment-profile--avatar-error (room-id)
  "Return the prefix of room avatar errors in ROOM-ID."
  (format "Error setting avatar in %s: " (neoment-room-display-name room-id)))

(defun neoment-profile--room-name-applied (room-id name message)
  "Show NAME as the user's name in ROOM-ID at once, then show MESSAGE."
  (neoment-apply-own-room-display-name room-id name)
  (neoment-room-info-refresh room-id)
  (neoment-notify--message message))

(defun neoment-profile--current-room-name (room-id)
  "Return the logged-in user's room-specific name in ROOM-ID, or nil."
  (neoment--room-member-name (neoment-user-id) room-id))

(defun neoment-profile--cached-global-name ()
  "Return the cached global display name of the logged-in user, or nil."
  (let ((name (car (gethash (neoment-user-id)
                            (neoment-client-display-names neoment--client)))))
    (and (stringp name) name)))

(defun neoment-profile--set-room-display-name (room-id input)
  "Set the user's display name in ROOM-ID to INPUT, trimmed.
An empty INPUT resets it to the profile name after confirmation."
  (let ((name (string-trim input))
        (room-name (neoment-room-display-name room-id))
        (error-prefix (neoment-profile--name-error room-id)))
    (cond
     ((equal name (neoment-profile--current-room-name room-id))
      (neoment-notify--message "Display name unchanged"))
     ((not (string-empty-p name))
      (neoment-profile--update-member
       room-id 'displayname name error-prefix
       (lambda ()
         (neoment-profile--room-name-applied
          room-id name (format "Display name in %s set to %s" room-name name)))))
     ((not (y-or-n-p (format "Use your profile name in %s? " room-name)))
      (neoment-notify--message "Operation canceled"))
     (t
      (neoment-profile--fetch
       (lambda ()
         (let ((profile-name (neoment-profile--get :displayname)))
           (neoment-profile--update-member
            room-id 'displayname profile-name error-prefix
            (lambda ()
              (neoment-profile--room-name-applied
               room-id profile-name
               (format "Display name in %s reset to your profile name"
                       room-name))))))
       error-prefix)))))

(defun neoment-profile--set-room-avatar (room-id file)
  "Upload the image FILE and make it the user's avatar in ROOM-ID."
  (let ((file (expand-file-name file))
        (room-name (neoment-room-display-name room-id)))
    (cond
     ((not (file-regular-p file))
      (neoment-notify--error (concat "File does not exist: " file)))
     ((not (string-prefix-p "image/" (neoment-media-mimetype file)))
      (neoment-notify--error (concat "Not an image file: " file)))
     (t
      (let ((client neoment--client))
        (neoment-media-upload
         file
         (lambda (result)
           (when (eq client neoment--client)
             (if-let* ((err (plist-get result :error)))
                 (neoment-notify--error (concat "Error uploading avatar: "
                                                (neoment-http-error-message err)))
               (neoment-profile--update-member
                room-id 'avatar_url (plist-get (plist-get result :ok) :url)
                (neoment-profile--avatar-error room-id)
                (lambda ()
                  (neoment-room-info-refresh room-id)
                  (neoment-notify--message
                   (format "Avatar in %s updated" room-name)))))))))))))

(defun neoment-profile--reset-room-avatar (room-id)
  "Reset the user's avatar in ROOM-ID to the profile avatar, after confirmation."
  (let ((room-name (neoment-room-display-name room-id))
        (error-prefix (neoment-profile--avatar-error room-id)))
    (if (not (y-or-n-p (format "Use your profile avatar in %s? " room-name)))
        (neoment-notify--message "Operation canceled")
      (neoment-profile--fetch
       (lambda ()
         (let ((avatar (neoment-profile--get :avatar-url)))
           (neoment-profile--fetch-member
            room-id error-prefix
            (lambda (content)
              (if (equal (neoment-profile--string
                          (neoment-json-get content 'avatar_url))
                         avatar)
                  (neoment-notify--message "Already using your profile avatar")
                (neoment-profile--put-member
                 room-id content 'avatar_url avatar error-prefix
                 (lambda ()
                   (neoment-room-info-refresh room-id)
                   (neoment-notify--message
                    (format "Avatar in %s reset to your profile avatar"
                            room-name)))))))))
       error-prefix))))

;;;###autoload
(defun neoment-set-room-display-name ()
  "Set your display name in the room of the current buffer.
Works in a room buffer or a room information buffer, wherever point is.
The prompt starts with your current name in the room; an empty name
resets it to your profile name, after confirmation.

Changing your global profile name later (`neoment-profile-set-display-name'
or another client) makes the server replace this room name in every
room."
  (interactive)
  (when-let* ((room-id (neoment-profile--room-target)))
    (neoment-profile--set-room-display-name
     room-id
     (read-string (format "Display name in %s: " (neoment-room-display-name room-id))
                  (or (neoment-profile--current-room-name room-id)
                      (neoment-profile--cached-global-name))))))

;;;###autoload
(defun neoment-set-room-avatar (&optional reset)
  "Set your avatar in the room of the current buffer from an image file.
Works in a room buffer or a room information buffer, wherever point is.
With a prefix argument RESET, reset it to your profile avatar instead,
see `neoment-reset-room-avatar'.

Changing your global profile avatar later makes the server replace this
room avatar in every room."
  (interactive "P")
  (if reset
      (neoment-reset-room-avatar)
    (when-let* ((room-id (neoment-profile--room-target)))
      (neoment-profile--set-room-avatar
       room-id
       (read-file-name (format "Avatar image for %s: "
                               (neoment-room-display-name room-id))
                       nil nil t nil #'neoment-profile--image-candidate-p)))))

;;;###autoload
(defun neoment-reset-room-avatar ()
  "Reset your avatar in the room of the current buffer to your profile avatar.
Works in a room buffer or a room information buffer, wherever point is,
after confirmation.

Changing your global profile avatar later makes the server replace the
avatar in every room."
  (interactive)
  (when-let* ((room-id (neoment-profile--room-target)))
    (neoment-profile--reset-room-avatar room-id)))

;;;###autoload (autoload 'neoment-room-my-profile-menu "neoment-profile" nil t)
(transient-define-prefix neoment-room-my-profile-menu ()
  "Menu of your own name and avatar in the room of the current buffer."
  ["My profile here"
   ("n" "Set my name here" neoment-set-room-display-name)
   ("a" "Set my avatar here" neoment-set-room-avatar)
   ("A" "Reset my avatar here" neoment-reset-room-avatar)])

;;;; Rendering

(defun neoment-profile--title (name width)
  "Return NAME centred in a rule WIDTH columns wide."
  (let* ((n (max 0 (- width (string-width name) 2)))
         (deco 'neoment-header-decoration))
    (concat (propertize (concat (make-string (floor n 2) ?─) " ") 'face deco)
            (propertize name 'face 'neoment-rooms-title)
            (propertize (concat " " (make-string (- n (floor n 2)) ?─)) 'face deco))))

(defun neoment-profile--hint (key label)
  "Return the hint line of the action LABEL bound to KEY."
  (propertize (format "[%s] %s" key label) 'face 'neoment-comment))

(cl-defun neoment-profile-render (&key (width 50))
  "Return the profile text of the logged-in user.
WIDTH is the window width."
  (let ((lines nil)
        (loaded (neoment-profile--get :loaded)))
    (cl-flet ((add (&rest strings) (dolist (s strings) (push s lines))))
      (add (neoment-profile--title "Profile" width))
      (unless (neoment-logged-in-p)
        (add "Not logged in"))
      (when (and loaded (neoment-logged-in-p))
        (add (propertize (if (neoment-events-mxc-p (neoment-profile--get :avatar-url))
                             "Avatar [o] open with attachment handler"
                           "No image")
                         'face 'neoment-comment 'neoment-avatar t)))
      (when (neoment-logged-in-p)
        (add (concat "User ID: " (neoment-user-id)))
        (cond
         (loaded
          (add (concat "Display name: "
                       (or (neoment-profile--get :displayname)
                           (propertize "(none)" 'face 'neoment-comment)))))
         ((neoment-profile--get :failed)
          (add (concat "Profile could not be loaded "
                       (propertize "[g] retry" 'face 'neoment-comment))))
         (t (add "Loading profile…")))
        (add ""
             (neoment-profile--hint "n" "set display name")
             (neoment-profile--hint "a" "set avatar")
             (neoment-profile--hint "A" "remove avatar"))))
    (string-join (nreverse lines) "\n")))

;;;; Buffer

(defvar-local neoment-profile--avatar-zoomed nil
  "Non-nil when the avatar is shown at window size.")

(defvar-local neoment-profile--avatar-shown nil
  "Non-nil when the avatar image is displayed.")

(defvar-keymap neoment-profile-mode-map
  :doc "Keymap of `neoment-profile-mode'."
  :parent special-mode-map
  "n" #'neoment-profile-set-display-name
  "a" #'neoment-profile-set-avatar
  "A" #'neoment-profile-remove-avatar
  "o" #'neoment-profile-open-avatar
  "z" #'neoment-profile-toggle-avatar-zoom
  "g" #'revert-buffer
  "q" #'neoment-profile-quit
  "?" #'describe-mode)

(define-derived-mode neoment-profile-mode special-mode "Neoment Profile"
  "Major mode for the Neoment profile buffer.

\\{neoment-profile-mode-map}"
  (setq-local buffer-undo-list t
              revert-buffer-function #'neoment-profile--revert)
  (visual-line-mode 1))

(defun neoment-profile--show-avatar (file)
  "Display the avatar FILE above the avatar line of the current buffer."
  (let* ((window (get-buffer-window (current-buffer)))
         (size (and window (neoment-media-avatar-size
                            window neoment-profile--avatar-zoomed)))
         (image (and size
                     (ignore-errors
                       (create-image file nil nil
                                     :max-width (car size)
                                     :max-height (cdr size))))))
    (when image
      (let ((pos (text-property-any (point-min) (point-max) 'neoment-avatar t))
            (inhibit-read-only t))
        (when pos
          (save-excursion
            (goto-char pos)
            (insert (propertize " " 'display image) "\n"))
          (setq neoment-profile--avatar-shown t))))))

(defun neoment-profile-render-buffer ()
  "Re-render the current profile buffer."
  (let* ((window (get-buffer-window (current-buffer)))
         (line (line-number-at-pos))
         (inhibit-read-only t)
         (avatar (neoment-profile--get :avatar-url))
         (buffer (current-buffer)))
    (erase-buffer)
    (insert (neoment-profile-render :width (if window (window-width window) 50)))
    (goto-char (point-min))
    (forward-line (1- line))
    (setq neoment-profile--avatar-shown nil)
    (when (and window (display-graphic-p (window-frame window))
               (neoment-profile--get :loaded)
               (neoment-events-mxc-p avatar))
      (neoment-media-image-file
       avatar (lambda (result)
                (when (and (plist-get result :ok) (buffer-live-p buffer))
                  (with-current-buffer buffer
                    ;; Skip an image of an avatar replaced meanwhile.
                    (when (equal avatar (neoment-profile--get :avatar-url))
                      (neoment-profile--show-avatar (plist-get result :ok))))))))))

(defun neoment-profile--buffer ()
  "Return the live profile buffer, or nil."
  (let ((buffer (get-buffer neoment-profile-buffer-name)))
    (and (buffer-live-p buffer)
         (eq (buffer-local-value 'major-mode buffer) 'neoment-profile-mode)
         buffer)))

(defun neoment-profile--start-fetch ()
  "Forget a failed fetch, re-render the profile buffer and fetch again.
The buffer shows `Loading profile…' until the answer, unless a profile
was already loaded."
  (neoment-profile--put :failed nil)
  (neoment-profile--refresh-buffer)
  (neoment-profile--fetch))

(defun neoment-profile--revert (&rest _)
  "Fetch the profile again, the `revert-buffer-function' of the buffer.
When not logged in, show `Not logged in' instead."
  (if (neoment-logged-in-p)
      (neoment-profile--start-fetch)
    (neoment-notify--error "Not logged in")
    (neoment-profile--refresh-buffer)))

(defun neoment-profile--refresh-buffer ()
  "Re-render the profile buffer, if one is open."
  (when-let* ((buffer (neoment-profile--buffer)))
    ;; Render in the buffer's window, so its window point keeps the line.
    (if-let* ((window (get-buffer-window buffer t)))
        (with-selected-window window (neoment-profile-render-buffer))
      (with-current-buffer buffer (neoment-profile-render-buffer)))))

;;;###autoload
(defun neoment-profile ()
  "Show the profile of the logged-in user.
It is shown in the selected window, or next to the room list when the
room list is selected.  The profile is fetched again each time."
  (interactive)
  (if (not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in")
    (let ((buffer (or (neoment-profile--buffer)
                      (with-current-buffer (get-buffer-create neoment-profile-buffer-name)
                        (neoment-profile-mode)
                        (current-buffer)))))
      (select-window (neoment-rooms-target-window))
      (switch-to-buffer buffer)
      (neoment-profile--start-fetch)
      buffer)))

(defun neoment-profile-open-avatar ()
  "Open the avatar with the attachment handler."
  (interactive)
  (let ((avatar (neoment-profile--get :avatar-url)))
    (if (not (neoment-events-mxc-p avatar))
        (neoment-notify--message "No avatar image to open")
      (neoment-media-open-image avatar
                                (or (neoment-profile--get :displayname)
                                    (neoment-user-id))
                                'avatar))))

(defun neoment-profile-toggle-avatar-zoom ()
  "Toggle the avatar between 16x8 and the window size."
  (interactive)
  (if (not neoment-profile--avatar-shown)
      (neoment-notify--message "No avatar image to zoom")
    (setq neoment-profile--avatar-zoomed (not neoment-profile--avatar-zoomed))
    (neoment-profile-render-buffer)))

(defun neoment-profile-quit ()
  "Kill the profile buffer and close its window.
A window created to show the buffer is deleted; a window that already
existed shows its previous buffer again."
  (interactive)
  (quit-window t))

(provide 'neoment-profile)
;;; neoment-profile.el ends here
