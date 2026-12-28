;;; neoment-media.el --- Media download and upload  -*- lexical-binding: t; -*-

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

;; Authenticated media download (only mxc:// URLs, the token only in a
;; header) and decryption of encrypted files, inline images and zoom,
;; opening and saving attachments, uploads, clipboard images and hover
;; popups.
;;
;; A file for a message to an encrypted room is encrypted before it is
;; uploaded: `neoment-media-upload' tells the server its name, type and
;; content, so it is called for a message only when the room is known to
;; be unencrypted.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'mailcap)
(require 'url-parse)
(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-crypto)
(require 'neoment-decrypt)
(require 'neoment-encrypt)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-notify)
(require 'neoment-storage)
(require 'neoment-room)

(declare-function neoment-compose-open "neoment-compose")
(declare-function neoment-emoji-label "neoment-emoji")
(declare-function neoment-player-play "neoment-player" (file))
(declare-function posframe-show "posframe")
(declare-function posframe-hide "posframe")
;; image.el is not preloaded in Emacs builds without window-system support.
(declare-function image-animate "image")
(declare-function image-animate-timer "image")
(declare-function image-multi-frame-p "image")
(declare-function image-size "image.c")

;;;; Download

(defvar neoment-media--downloads (make-hash-table :test 'equal)
  "The files being downloaded or decrypted, by their final name.
A value is (CANCEL . CALLBACKS), CANCEL being a function that ends the
request.")

(defvar neoment-media--undecryptable (make-hash-table :test 'equal)
  "Set of the encrypted files that failed to decrypt, by `neoment-media--hash'.
They are not requested again for inline display this session, until one
is decrypted after all.")

(defvar neoment-media--waiting-rooms nil
  "Ids of the rooms with inline images that wait for the encryption helper.")

(defun neoment-media--partial-file (path suffix)
  "Return the unfinished file with SUFFIX of the encrypted download to PATH.
Its name is ASCII, since the helper takes names as UTF-8 while Emacs
uses `file-name-coding-system'.  It belongs to PATH only: one media can
be downloaded to several files at once."
  (expand-file-name
   (concat (secure-hash 'sha256 (encode-coding-string (file-name-nondirectory path) 'utf-8))
           suffix)
   (file-name-directory path)))

(defun neoment-media--delete-partial-files (path)
  "Delete the unfinished files of the download to PATH."
  (dolist (part (list (concat path ".part")
                      (neoment-media--partial-file path ".part")
                      (neoment-media--partial-file path ".plain.part")))
    (when (file-exists-p part)
      (ignore-errors (delete-file part)))))

(defun neoment-media--forget-downloads ()
  "Forget the downloads in flight and delete their partial files.
Run when the session ends: their callbacks will never run, so the next
request for one of these files downloads it again.  What is known about
encrypted files is forgotten too."
  (maphash (lambda (path entry)
             ;; It would go on writing to the partial file.
             (funcall (car entry))
             (neoment-media--delete-partial-files path))
           neoment-media--downloads)
  (clrhash neoment-media--downloads)
  (clrhash neoment-media--undecryptable)
  (setq neoment-media--waiting-rooms nil))

;; After `neoment-crypto-stop', so that the helper writes no file anymore.
(add-hook 'neoment-http-shutdown-hook #'neoment-media--forget-downloads 50)
(add-hook 'neoment-client-reset-hook #'neoment-media--forget-downloads 50)

(defun neoment-media-sanitize (name)
  "Return NAME with characters unsafe in file names replaced."
  (replace-regexp-in-string "[^[:alnum:]._$-]" "_" name))

(defconst neoment-media--hash-length 32
  "Number of hex characters of the mxc:// URL hash in media file names.")

(defconst neoment-media--max-stem-bytes 150
  "Most UTF-8 bytes of the readable part of a media file name.
With the hash, an extension and the \".part\" suffix, a name stays
well below the 255-byte limit of common filesystems.")

(defun neoment-media--cap-stem (stem)
  "Return STEM cut by whole characters to `neoment-media--max-stem-bytes'."
  ;; Each character takes at least one byte, so no more than the byte
  ;; limit in characters can fit: start there to keep this linear.
  (let ((end (min (length stem) neoment-media--max-stem-bytes)))
    (while (> (string-bytes (encode-coding-string (substring stem 0 end) 'utf-8))
              neoment-media--max-stem-bytes)
      (setq end (1- end)))
    (substring stem 0 end)))

(defun neoment-media--hash (mxc encryption)
  "Return the hash in the name of the file MXC.
For an encrypted file it also stands for ENCRYPTION, so that a file
stored for the same URL without it, or with another key, is not taken
for this one."
  (substring (secure-hash 'sha256
                          (if encryption
                              (string-join (list mxc (plist-get encryption :key)
                                                 (plist-get encryption :iv)
                                                 (plist-get encryption :sha256))
                                           "\n")
                            mxc))
             0 neoment-media--hash-length))

(defun neoment-media--file-name (mxc name &optional encryption)
  "Return the media file name for MXC requested as NAME.
The result is \"<stem>-<hash><ext>\": NAME is sanitised, its extension
is kept at the end when it is 1 to 15 ASCII letters or digits, the stem
is length-capped (\"media\" when empty) and the hash comes from MXC and
ENCRYPTION, see `neoment-media--hash'."
  (let* ((clean (neoment-media-sanitize (or name "")))
         (ext (file-name-extension clean t))
         (ext (if (and ext (string-match-p "\\`\\.[A-Za-z0-9]\\{1,15\\}\\'" ext))
                  ext
                ""))
         (stem (neoment-media--cap-stem
                (substring clean 0 (- (length clean) (length ext)))))
         (stem (if (string-empty-p stem) "media" stem)))
    (concat stem "-" (neoment-media--hash mxc encryption) ext)))

(defun neoment-media--path (mxc name encryption)
  "Return the full name of the file of `neoment-media--file-name'.
MXC, NAME and ENCRYPTION are as there."
  (expand-file-name (neoment-media--file-name mxc name encryption)
                    (neoment-storage-media-dir)))

(defun neoment-media-download (mxc name callback &optional encryption)
  "Download the media MXC, requested as NAME, to the media directory.
The file is named by `neoment-media--file-name', so it belongs to MXC
only.  CALLBACK receives (:ok PATH) or (:error ERR).  Only mxc:// URLs
are fetched, with the token in a header.  A file already present is
reused and concurrent downloads of the same file are merged.
ENCRYPTION is that of an encrypted file, as in
`neoment-events--media-source'.  Such a file is decrypted before
CALLBACK is called; the :code of ERR is then as in
`neoment-decrypt-file'."
  (let ((url (and (neoment-events-mxc-p mxc) (neoment-events-mxc-to-url mxc))))
    (if (not url)
        (funcall callback (list :error (list :error "Not homeserver media")))
      (let* ((path (neoment-media--path mxc name encryption))
             (entry (gethash path neoment-media--downloads)))
        (cond
         ((file-exists-p path)
          (neoment-storage--set-private-modes path #o600)
          (funcall callback (list :ok path)))
         (entry
          (push callback (cdr entry)))
         ((and encryption (not (eq (neoment-crypto-status) 'ready)))
          (funcall callback (list :error (neoment-decrypt-lost-error))))
         (t
          (setq entry (list #'ignore callback))
          (puthash path entry neoment-media--downloads)
          (neoment-media--delete-partial-files path)
          (let ((part (if encryption
                          (neoment-media--partial-file path ".part")
                        (concat path ".part")))
                (plain (neoment-media--partial-file path ".plain.part")))
            (neoment-api-request
             'get url :as 'file :output-file part
             :send-function
             (lambda (send)
               (let ((process (funcall send)))
                 (setcar entry (neoment-http-cancel-function process))
                 process))
             :callback
             (lambda (result)
               (let ((err (plist-get result :error)))
                 (if (or err (null encryption))
                     (neoment-media--end-download path part err)
                   (neoment-decrypt-file
                    encryption part plain
                    (lambda (err)
                      (let ((hash (neoment-media--hash mxc encryption)))
                        (cond
                         ((null err) (remhash hash neoment-media--undecryptable))
                         ((not (equal (plist-get err :code) "lost"))
                          (puthash hash t neoment-media--undecryptable))))
                      (neoment-media--end-download path plain err))))))))))))))

(defun neoment-media--end-download (path file err)
  "End the download to PATH and call its callbacks.
FILE is the complete file, which gets the name PATH, unless ERR is
non-nil.  They get an error too when that fails.  A callback that fails
or is quit does not keep the others from running."
  (let ((callbacks (cdr (gethash path neoment-media--downloads))))
    (remhash path neoment-media--downloads)
    (unless err
      (condition-case failure
          (progn
            (neoment-storage--set-private-modes file #o600)
            (rename-file file path t))
        (error (setq err (list :error (error-message-string failure))))))
    (neoment-media--delete-partial-files path)
    (dolist (callback (reverse callbacks))
      (condition-case nil
          (neoment-http--safe-call callback (if err (list :error err) (list :ok path)))
        (quit nil)))))

(defun neoment-media--download-attachment (attachment name callback)
  "Download ATTACHMENT, or a thumbnail, as NAME, decrypting it if needed.
NAME and CALLBACK are as in `neoment-media-download'."
  (neoment-media-download (plist-get attachment :mxc-url) name callback
                          (plist-get attachment :encryption)))

(defun neoment-media-image-file (mxc callback)
  "Download the image MXC to a file named after it and call CALLBACK."
  (neoment-media-download mxc "image" callback))

;;;; Inline images

(defvar-local neoment-media--render-tick 0
  "Counter bumped by each render, so late images are dropped.")

(defconst neoment-media-image-default-height 0.2
  "Default max height of an inline image, as a fraction of the usable height.
See `neoment-media--usable-height'.")

(defconst neoment-media--min-height 0.05
  "Smallest max height of an inline image, as a fraction of the usable height.")

(defconst neoment-media--max-height 1.0
  "Largest max height of an inline image, as a fraction of the usable height.")

(defconst neoment-media--resize-step 1.25
  "Factor applied by each image resize.")

(defconst neoment-media--image-help "z: zoom, +/-: resize, o: open"
  "Help shown when hovering an inline image.")

(defvar-keymap neoment-media-image-map
  :doc "Keymap active with the cursor on an inline image.
Other keys fall through to `neoment-room-mode-map'."
  "z" #'neoment-room-toggle-image-zoom
  "+" #'neoment-room-image-enlarge
  "-" #'neoment-room-image-shrink
  "o" #'neoment-room-image-open)

(defun neoment-media--image-fraction (key)
  "Return the max height of KEY's inline image, as a fraction of the usable height."
  (or (alist-get key neoment-room--image-heights nil nil #'equal)
      neoment-media-image-default-height))

(defun neoment-media--set-image-fraction (key fraction)
  "Set the max height of KEY's inline image to FRACTION of the usable height.
FRACTION is clamped to the allowed range; nil (or the default) removes
the entry.  Return the fraction now in effect."
  (let ((value (and fraction
                    (min neoment-media--max-height
                         (max neoment-media--min-height fraction)))))
    (when (and value (< (abs (- value neoment-media-image-default-height)) 1e-9))
      (setq value nil))
    (setf (alist-get key neoment-room--image-heights nil t #'equal) value)
    (neoment-media--image-fraction key)))

(defun neoment-media--image-attachment (message)
  "Return the image (or video thumbnail) attachment of MESSAGE, or nil."
  (let ((attachment (neoment-message-attachment message)))
    (pcase (plist-get attachment :type)
      ('image attachment)
      ((or 'video 'location) (plist-get attachment :thumbnail)))))

(defun neoment-media-image-size (window image-width image-height fraction)
  "Return (MAX-WIDTH . MAX-HEIGHT) in pixels for an image in WINDOW.
IMAGE-WIDTH and IMAGE-HEIGHT are the real size, when known; each caps
the limit only when it is a number of at least 1, and any other value
is ignored so the window limit applies.  FRACTION is the max height as a
fraction of the usable height of WINDOW (see `neoment-media--usable-height'),
so at 1.0 the image fits in the window with the line above it."
  (let* ((char (frame-char-width (window-frame window)))
         (max-w (* char (max 1 (- (window-width window) 4))))
         (max-h (* fraction (neoment-media--usable-height window))))
    (cl-flet ((usable (x) (and (numberp x) (>= x 1))))
      (cons (truncate (if (usable image-width) (min image-width max-w) max-w))
            (truncate (if (usable image-height) (min image-height max-h) max-h))))))

(defconst neoment-media--reserved-lines 3
  "Lines of window height a full-size image or zoomed avatar leaves free.
They keep the line above it (its attachment bubble line, or a title),
the line after it and a spare line visible.  Used by
`neoment-media-avatar-size' and `neoment-media--usable-height'.")

(defun neoment-media--line-height (window)
  "Return the default line height of WINDOW in pixels.
It includes any `line-spacing' of the buffer of WINDOW or its frame."
  (window-default-line-height window))

(defun neoment-media--scroll-margin (window)
  "Return the effective `scroll-margin' of WINDOW in lines.
Like redisplay: `scroll-margin' limited by the body lines of WINDOW
times `maximum-scroll-margin' (0.25 when it is not a float, clamped to
0.0-0.5) and by half the body lines less one; 0 when `scroll-margin' is
not a positive integer."
  (let ((lines (/ (window-body-height window t) (neoment-media--line-height window)))
        (ratio (if (floatp maximum-scroll-margin)
                   (min 0.5 (max 0.0 maximum-scroll-margin))
                 0.25)))
    (if (and (integerp scroll-margin) (> scroll-margin 0))
        (max 0 (min scroll-margin (/ (1- lines) 2) (truncate (* lines ratio))))
      0)))

(defun neoment-media--usable-height (window)
  "Return the usable height of WINDOW for inline images, in pixels.
It is the body height minus `neoment-media--reserved-lines' lines and
twice the effective scroll margin, but at least one line.  A line is
`neoment-media--line-height'."
  (let ((line (neoment-media--line-height window)))
    (max line (- (window-body-height window t)
                 (* (+ neoment-media--reserved-lines
                       (* 2 (neoment-media--scroll-margin window)))
                    line)))))

(defun neoment-media-avatar-size (window zoomed)
  "Return (MAX-WIDTH . MAX-HEIGHT) in pixels for an avatar in WINDOW.
When WINDOW is non-nil and ZOOMED is non-nil, the size is the window
body width and the body height minus
`neoment-media--reserved-lines' lines, but at least one line.
Otherwise it is 16x8 characters of the frame of WINDOW, or of the
selected frame when WINDOW is nil."
  (let ((frame (if window (window-frame window) (selected-frame))))
    (if (and window zoomed)
        (let ((line (frame-char-height frame)))
          (cons (window-body-width window t)
                (max line (- (window-body-height window t)
                             (* neoment-media--reserved-lines line)))))
      (cons (* 16 (frame-char-width frame)) (* 8 (frame-char-height frame))))))

(defun neoment-media--image-window (buffer)
  "Return the window to size BUFFER's inline images for, or nil.
A window on a graphical frame is preferred, from any frame."
  (or (seq-find (lambda (w) (display-graphic-p (window-frame w)))
                (get-buffer-window-list buffer nil t))
      (get-buffer-window buffer t)))

(defun neoment-media--create-image (file key window)
  "Return the image of FILE for message KEY sized for WINDOW, or nil."
  (let* ((room (neoment-room--buffer-room))
         (message (and room (neoment-room-get-message room key)))
         (attachment (and message (neoment-media--image-attachment message)))
         (size (and window (neoment-media-image-size
                            window (plist-get attachment :width)
                            (plist-get attachment :height)
                            (neoment-media--image-fraction key)))))
    (and size (ignore-errors
                (create-image file nil nil :max-width (car size)
                              :max-height (cdr size))))))

(defun neoment-media--image-text (image file key)
  "Return the image line text showing IMAGE (from FILE) for message KEY."
  (let* ((line (propertize " " 'display image 'neoment-image-file file
                           'help-echo neoment-media--image-help))
         (text (progn
                 (add-text-properties 0 (length line)
                                      (list 'keymap neoment-media-image-map) line)
                 (concat "\n" line))))
    (add-text-properties 0 (length text)
                         (list 'neoment-message key 'neoment-decoration t
                               'neoment-image key)
                         text)
    text))

(defun neoment-media--place-image (buffer tick marker file key)
  "Show the image FILE on a line below the line at MARKER in BUFFER.
That line is the message's attachment bubble line.
KEY is the message.  Nothing happens when BUFFER was re-rendered since
TICK.  MARKER is released."
  (unwind-protect
      (when (and (buffer-live-p buffer)
                 (= tick (buffer-local-value 'neoment-media--render-tick buffer)))
        (with-current-buffer buffer
          (let ((image (neoment-media--create-image file key (neoment-media--image-window buffer))))
            (when (and image (marker-position marker)
                       (not (neoment-room--image-position key)))
              (let ((inhibit-read-only t))
                (save-excursion
                  (goto-char marker)
                  (goto-char (line-end-position))
                  (insert (neoment-media--image-text image file key))))))))
    (set-marker marker nil)))

(defun neoment-media--remove-images ()
  "Delete the inline image lines of the current buffer."
  (let ((inhibit-read-only t)
        (pos (point-min)))
    (while (setq pos (text-property-not-all pos (point-max) 'neoment-image nil))
      (delete-region pos (or (next-single-property-change pos 'neoment-image)
                             (point-max))))))

(defvar-local neoment-media--reaction-images nil
  "Hash table of the sized reaction images, keyed by (KEY . LINE-HEIGHT).
A value of `invalid' marks a file that cannot be shown.")

(defvar-local neoment-media--reaction-images-height nil
  "Line height the images in `neoment-media--reaction-images' were sized for.")

(defun neoment-media--reaction-image (file key window)
  "Return the image of FILE for the reaction KEY in WINDOW, or nil.
The image is one text line tall, at most 4 columns wide and centred on
the line.  It is nil when Emacs cannot display the type of FILE.
The size follows the font of WINDOW's buffer, so `text-scale-mode'
counts.  Images are cached in the buffer by KEY and that line height."
  (let* ((height (window-default-font-height window))
         (cache-key (cons key height)))
    (unless (and neoment-media--reaction-images
                 (eql neoment-media--reaction-images-height height))
      (setq neoment-media--reaction-images (make-hash-table :test 'equal)
            neoment-media--reaction-images-height height))
    (let ((cached (gethash cache-key neoment-media--reaction-images 'none)))
      (cond
       ((eq cached 'invalid) nil)
       ((not (eq cached 'none)) cached)
       (t
        (let* ((type (ignore-errors (image-type-from-file-header file)))
               (image (and type (image-type-available-p type)
                           (ignore-errors
                             (create-image file type nil
                                           :height height
                                           :max-width (* 4 (window-font-width window))
                                           :ascent 'center))))
               ;; `create-image' loads lazily: load it now, so a file
               ;; whose data is broken keeps the label, not an empty box.
               (image (and image
                           (ignore-errors (image-size image t (window-frame window)))
                           image)))
          (puthash cache-key (or image 'invalid) neoment-media--reaction-images)
          image))))))

(defun neoment-media--apply-reaction-image (buffer tick key file)
  "Draw the image FILE over every label of the reaction KEY in BUFFER.
Nothing happens when BUFFER is dead, was re-rendered since TICK, or the
image cannot be shown.  The buffer text does not change."
  (when (and (buffer-live-p buffer)
             (= tick (buffer-local-value 'neoment-media--render-tick buffer)))
    (with-current-buffer buffer
      (when-let* ((window (neoment-media--image-window buffer))
                  ((display-graphic-p (window-frame window)))
                  ((buffer-local-value 'neoment-reaction-images buffer))
                  (image (neoment-media--reaction-image file key window)))
        (let ((pos (point-min))
              (end nil))
          (with-silent-modifications
            (while (setq pos (next-single-property-change pos 'neoment-reaction-image))
              (setq end (or (next-single-property-change pos 'neoment-reaction-image)
                            (point-max)))
              (when (equal (get-text-property pos 'neoment-reaction-image) key)
                (put-text-property pos end 'display image))
              (setq pos end))))))))

(defvar neoment-media--failed-reaction-images (make-hash-table :test 'equal)
  "Set of the custom reaction keys whose image download failed for good.
They are not requested again for inline display this session.")

(defun neoment-media--permanent-failure-p (err)
  "Return non-nil if the download error ERR will not go away on a retry.
That is an HTTP 4xx status other than 408 (timeout) and 429 (rate
limit); network errors and 5xx statuses may be transient."
  (let ((status (plist-get err :status)))
    (and (integerp status) (<= 400 status 499) (not (memq status '(408 429))))))

(defun neoment-media--add-reaction-images (buffer tick)
  "Request the image of each custom reaction key shown in BUFFER.
Each image is drawn as soon as it is available, unless BUFFER was
re-rendered since TICK.  Failures leave the text labels, and a key whose
download failed for good is not requested again."
  (let ((keys nil)
        (pos (point-min)))
    (while (setq pos (next-single-property-change pos 'neoment-reaction-image))
      (let ((key (get-text-property pos 'neoment-reaction-image)))
        (when (and key (not (member key keys))
                   (not (gethash key neoment-media--failed-reaction-images)))
          (push key keys))))
    (dolist (key (nreverse keys))
      (ignore-errors
        (neoment-media-image-file
         key (lambda (result)
               (cond
                ((plist-get result :ok)
                 (neoment-media--apply-reaction-image
                  buffer tick key (plist-get result :ok)))
                ((neoment-media--permanent-failure-p (plist-get result :error))
                 (puthash key t neoment-media--failed-reaction-images)))))))))

(defun neoment-media--rescale-reaction-images ()
  "Size the custom reaction images of the current buffer to its font again.
Run from `text-scale-mode-hook'; cached files are drawn at once."
  (when-let* ((window (neoment-media--image-window (current-buffer))))
    (when (and neoment-reaction-images
               (display-graphic-p (window-frame window)))
      (neoment-media--add-reaction-images (current-buffer) neoment-media--render-tick))))

(defun neoment-media--skip-image-p (mxc encryption)
  "Return non-nil when the encrypted image MXC is not to be shown inline.
That is one that failed to decrypt with ENCRYPTION and is not stored: a
command may have failed for an image that was shown before."
  (and (gethash (neoment-media--hash mxc encryption) neoment-media--undecryptable)
       (not (file-exists-p (neoment-media--path mxc "image" encryption)))))

(defun neoment-media-add-images ()
  "Add the inline images of the current room buffer (GUI frames only).
Custom reactions get their image too when `neoment-reaction-images'
is non-nil.  Automatic link previews are scheduled in every frame, see
`neoment-media-add-url-previews'.  An encrypted image that failed to
decrypt is not requested again, and one that waits for the encryption
helper is shown once that is ready."
  (cl-incf neoment-media--render-tick)
  (neoment-media-add-url-previews)
  (neoment-media--remove-images)
  (let ((window (neoment-media--image-window (current-buffer))))
    (when (and window (display-graphic-p (window-frame window)) (display-images-p))
      (when neoment-reaction-images
        (add-hook 'text-scale-mode-hook #'neoment-media--rescale-reaction-images nil t)
        (neoment-media--add-reaction-images (current-buffer) neoment-media--render-tick))
      (let ((buffer (current-buffer))
            (tick neoment-media--render-tick)
            (room (neoment-room--buffer-room))
            (pos (point-min))
            (pending nil))
        ;; Collect every bubble line first: placing an image shifts the text.
        (while (setq pos (text-property-any pos (point-max) 'neoment-image-anchor t))
          (let* ((key (get-text-property pos 'neoment-message))
                 (message (and key room (neoment-room-get-message room key)))
                 (image (and message (neoment-media--image-attachment message)))
                 (mxc (plist-get image :mxc-url)))
            (when (and (neoment-events-mxc-p mxc)
                       (not (neoment-media--skip-image-p mxc (plist-get image :encryption))))
              (push (list (copy-marker pos) key image) pending))
            ;; Adjacent bubble lines share one property run: go line by line.
            (setq pos (save-excursion (goto-char pos) (forward-line 1) (point)))))
        (pcase-dolist (`(,marker ,key ,image) (nreverse pending))
          (condition-case err
              (neoment-media--download-attachment
               image "image"
               (lambda (result)
                 (if (plist-get result :ok)
                     (neoment-media--place-image buffer tick marker
                                                 (plist-get result :ok) key)
                   (set-marker marker nil)
                   (when (equal (plist-get (plist-get result :error) :code) "lost")
                     (cl-pushnew (neoment-room-id room) neoment-media--waiting-rooms
                                 :test #'equal)
                     ;; The helper may be ready again by now.
                     (neoment-media--show-waiting-images)))))
            (error
             (set-marker marker nil)
             (message "neoment: inline image failed: %s" (error-message-string err)))))))))

(setq neoment-room-image-function #'neoment-media-add-images)

(defun neoment-media--show-waiting-images ()
  "Render the rooms whose images waited for the encryption helper again."
  (when (eq (neoment-crypto-status) 'ready)
    (let ((rooms neoment-media--waiting-rooms))
      (setq neoment-media--waiting-rooms nil)
      (mapc #'neoment-client-mark-room-changed rooms))))

(add-hook 'neoment-crypto-status-functions #'neoment-media--show-waiting-images)

(defun neoment-media--refresh-image (key)
  "Re-display KEY's inline image at its current size, without a render."
  (let ((pos (neoment-room--image-position key)))
    (when pos
      (let ((image (neoment-media--create-image
                    (get-text-property pos 'neoment-image-file) key
                    (or (neoment-media--image-window (current-buffer)) (selected-window)))))
        (when image
          (with-silent-modifications
            (put-text-property pos (1+ pos) 'display image)))))))

(defun neoment-media--start-above (window header image-end)
  "Return (START . VSCROLL) placing HEADER below the scroll margin of WINDOW.
HEADER is the start of the line to show first, at or above an image,
as chosen by `neoment-media--image-start', and IMAGE-END the end of the
image line.  Moving back from HEADER one screen line at a time, START is the
first one at least the effective scroll margin (in pixels) above
HEADER, so wrapped lines and images above count by their height, and
VSCROLL is 0.  When a screen line is taller than the room left by the
lines from HEADER through the image and the bottom margin (another
image), START is that line and VSCROLL the pixels of it to hide, so
HEADER is exactly the margin below the top of WINDOW."
  (let* ((margin (* (neoment-media--scroll-margin window)
                    (neoment-media--line-height window)))
         (room (- (window-body-height window t) margin
                  (cdr (window-text-pixel-size window header image-end))))
         (start header)
         (vscroll 0)
         (above 0))
    (save-excursion
      (while (and (< above margin) (> start (point-min)))
        (goto-char start)
        (vertical-motion -1 window)
        (if (>= (point) start)
            (setq above margin)
          (let ((height (cdr (window-text-pixel-size window (point) (1- header)))))
            (when (> height room)
              (setq vscroll (max 0 (- height margin))))
            (setq start (point) above height)))))
    (cons start vscroll)))

(defun neoment-media--message-header-start (pos key)
  "Return the start of message KEY's header line, at or above POS.
POS is on a line of KEY, such as its attachment bubble line.  When no
header line of KEY is found above it, return the start of POS's line."
  (save-excursion
    (goto-char pos)
    (let ((found nil)
          (done nil))
      (while (not (or found done))
        (let ((bol (line-beginning-position)))
          (cond ((not (equal (get-text-property bol 'neoment-message) key))
                 (setq done t))
                ((get-text-property bol 'neoment-header) (setq found bol))
                ((bobp) (setq done t))
                (t (forward-line -1)))))
      (or found (progn (goto-char pos) (line-beginning-position))))))

(defun neoment-media--image-start (window key point)
  "Return (START . VSCROLL) of WINDOW to show KEY's inline image whole.
POINT is the position of point, which must stay visible.  The top line,
placed below the effective scroll margin by `neoment-media--start-above',
is the message's header line when everything from it to the image fits
between the scroll margins (the usable height plus
`neoment-media--reserved-lines' lines, see
`neoment-media--usable-height').  Otherwise it is the line above the
image (its attachment bubble line), or POINT's line when POINT is above
that line, as on a reply's header or quote lines.  For a message whose
header line is its bubble line, the top line is always that line."
  (save-excursion
    (goto-char (neoment-room--image-position key))
    (let* ((image-end (line-end-position))
           (bubble (line-beginning-position 0))
           (header (neoment-media--message-header-start bubble key))
           (margin (* (neoment-media--scroll-margin window)
                      (neoment-media--line-height window)))
           (top (cond
                 ((= header bubble) bubble)
                 ((<= (cdr (window-text-pixel-size window header image-end))
                      (- (window-body-height window t) (* 2 margin)))
                  header)
                 ((< point bubble)
                  (goto-char point)
                  (line-beginning-position))
                 (t bubble))))
      (neoment-media--start-above window top image-end))))

(defun neoment-media--show-image (key)
  "Scroll the selected window so KEY's inline image is fully visible.
Only when the window shows the current buffer and the image is clipped:
the message's header line, or when the message does not fit the line
above the image (its attachment bubble line), then becomes the first
line below the effective scroll margin (see `neoment-media--image-start').
Point does not move: when it is above that line, its own line is used."
  (let ((window (selected-window))
        (pos (neoment-room--image-position key)))
    (when (and pos (eq (window-buffer window) (current-buffer)))
      (let ((visible (pos-visible-in-window-p pos window t)))
        (unless (and visible
                     (or (null (cddr visible))
                         (and (eql (nth 2 visible) 0) (eql (nth 3 visible) 0))))
          (let ((start (neoment-media--image-start window key (point))))
            (set-window-start window (car start))
            (set-window-vscroll window (cdr start) t t)))))))

(defun neoment-media--image-key-at-point (&optional header)
  "Return the message key of the inline image on the current line, or nil.
With HEADER, a message header line or the attachment bubble line the
image is shown below also gives its image."
  (let ((bol (line-beginning-position)))
    (or (get-text-property bol 'neoment-image)
        (and header
             (or (get-text-property bol 'neoment-header)
                 (get-text-property bol 'neoment-image-anchor))
             (let ((key (get-text-property bol 'neoment-message)))
               (and key (neoment-room--image-position key) key))))))

(defun neoment-room-toggle-image-zoom ()
  "Toggle the inline image of the current line between default and full height.
Works on the image line, on its message header line and on the
attachment bubble line it is shown below.  A resized image returns to
the default size."
  (interactive)
  (let ((key (neoment-media--image-key-at-point t)))
    (if (not key)
        (neoment-notify--message "No image on this line")
      (neoment-media--set-image-fraction
       key (and (= (neoment-media--image-fraction key) neoment-media-image-default-height)
                neoment-media--max-height))
      (neoment-media--refresh-image key)
      (neoment-media--show-image key))))

(defun neoment-media--resize (factor limit-message)
  "Multiply the max height of the image on this line by FACTOR.
Show LIMIT-MESSAGE when the size cannot change."
  (let ((key (neoment-media--image-key-at-point)))
    (if (not key)
        (neoment-notify--message "No image on this line")
      (let* ((old (neoment-media--image-fraction key))
             (new (neoment-media--set-image-fraction key (* old factor))))
        (if (= old new)
            (neoment-notify--message limit-message)
          (neoment-media--refresh-image key)
          (neoment-media--show-image key))))))

(defun neoment-room-image-enlarge ()
  "Enlarge the inline image under the cursor one step."
  (interactive)
  (neoment-media--resize neoment-media--resize-step "Image is at its maximum size"))

(defun neoment-room-image-shrink ()
  "Shrink the inline image under the cursor one step."
  (interactive)
  (neoment-media--resize (/ 1.0 neoment-media--resize-step) "Image is at its minimum size"))

;;;; Open and save

(defun neoment-media--system-open (target)
  "Open TARGET (a file or URL) with the system program."
  (cond
   ((string-match-p "\\`https?://" target) (browse-url target))
   ((eq system-type 'darwin) (call-process "open" nil 0 nil target))
   ((eq system-type 'windows-nt) (w32-shell-execute "open" target))
   (t (call-process "xdg-open" nil 0 nil target))))

(declare-function w32-shell-execute "w32fns.c")

(defun neoment-media-default-open-handler (path attachment)
  "Open PATH for ATTACHMENT: audio in the player, the rest in the system program.
Audio uses the `mpv' based player unless `mpv' is missing or the
platform cannot reach its control channel (Windows)."
  (if (and (eq (plist-get attachment :type) 'audio)
           (not (eq system-type 'windows-nt))
           (executable-find "mpv"))
      (progn (require 'neoment-player)
             (neoment-player-play path))
    (neoment-media--system-open path)))

(defun neoment-media--call-handler (path attachment)
  "Call `neoment-on-open-attachment-function' with PATH and ATTACHMENT."
  (funcall neoment-on-open-attachment-function path attachment))

(defun neoment-media--mxc-at-point ()
  "Return (MXC TITLE ORIGIN) for an mxc emoticon or reaction at point."
  (let ((emoticon (get-text-property (point) 'neoment-emoticon))
        (reaction (get-text-property (point) 'neoment-reaction)))
    (cond
     ((and emoticon (neoment-events-mxc-p (plist-get emoticon :url)))
      (list (plist-get emoticon :url) (plist-get emoticon :title) 'emoticon))
     ((and reaction (neoment-events-mxc-p (plist-get reaction :key)))
      (let* ((shortcode (plist-get reaction :shortcode))
             (name (and shortcode (string-trim shortcode ":+" ":+"))))
        (list (plist-get reaction :key)
              (if (and name (not (string-empty-p name)))
                  name
                (plist-get reaction :key))
              'reaction))))))

(defconst neoment-media--mimetype-extensions
  '(("video/mp4" . ".mp4")
    ("video/webm" . ".webm")
    ("video/quicktime" . ".mov")
    ("audio/mpeg" . ".mp3")
    ("audio/mp4" . ".m4a")
    ("audio/ogg" . ".ogg")
    ("audio/opus" . ".opus")
    ("image/jpeg" . ".jpg")
    ("image/png" . ".png")
    ("image/gif" . ".gif")
    ("image/webp" . ".webp")
    ("image/svg+xml" . ".svg")
    ("image/avif" . ".avif")
    ("image/heic" . ".heic")
    ("image/bmp" . ".bmp")
    ("image/tiff" . ".tiff")
    ("image/x-icon" . ".ico")
    ("image/vnd.microsoft.icon" . ".ico")
    ("text/plain" . ".txt"))
  "Preferred extensions of common types, checked before `mailcap'.
The system tables can map a type to an unusual extension first, for
example \"audio/mpeg\" to \".m4a\".")

(defun neoment-media--mimetype-extension (mimetype)
  "Return the file extension (with a leading dot) for MIMETYPE, or nil.
Parameters after a \";\" and case are ignored."
  (when (stringp mimetype)
    (let ((type (downcase (string-trim (car (split-string mimetype ";"))))))
      (unless (string-empty-p type)
        (or (cdr (assoc type neoment-media--mimetype-extensions))
            (progn
              (mailcap-parse-mimetypes)
              (let ((ext (car (rassoc type mailcap-mime-extensions))))
                (and (stringp ext) (not (string-empty-p ext)) ext))))))))

(defun neoment-media--file-tool-mimetype (file)
  "Return the mime type the `file' tool reports for FILE, or nil.
Only the first line of its output is used; errors are not mixed in.
Nil is returned when the tool is missing or prints nothing."
  (when (executable-find "file")
    (let ((default-directory temporary-file-directory))
      (with-temp-buffer
        (call-process "file" nil '(t nil) nil
                      "--mime-type" "-b" (expand-file-name file))
        (let ((line (string-trim (car (split-string (buffer-string) "\n")))))
          (and (not (string-empty-p line)) line))))))

(defun neoment-media--image-mimetype (file)
  "Return the image mimetype of FILE from its content, or nil.
The first bytes are checked for PNG, JPEG, GIF and WebP signatures,
then the `file' tool is asked when it exists.  Only image types count."
  (let ((head (with-temp-buffer
                (set-buffer-multibyte nil)
                (insert-file-contents-literally file nil 0 16)
                (buffer-string))))
    (cond
     ((string-prefix-p "\x89PNG\r\n\x1a\n" head) "image/png")
     ((string-prefix-p "\xff\xd8\xff" head) "image/jpeg")
     ((or (string-prefix-p "GIF87a" head) (string-prefix-p "GIF89a" head)) "image/gif")
     ((and (>= (length head) 12)
           (string-prefix-p "RIFF" head)
           (equal (substring head 8 12) "WEBP"))
      "image/webp")
     (t
      (let ((out (neoment-media--file-tool-mimetype file)))
        (and out (string-prefix-p "image/" out) out))))))

(defun neoment-media--image-type-and-extension (file)
  "Return (MIMETYPE . EXTENSION) for the image FILE.
The type is detected from the content.  When it is unknown or has no
known extension, the pair \"image/png\" and \".png\" is used, so the
type and the extension always agree."
  (let* ((mimetype (neoment-media--image-mimetype file))
         (ext (and mimetype (neoment-media--mimetype-extension mimetype))))
    (if ext
        (cons mimetype ext)
      (cons "image/png" ".png"))))

(defun neoment-media--open-image-file (cache mxc name origin &optional opener)
  "Open the downloaded image CACHE of MXC as NAME, with ORIGIN.
CACHE is copied in the media directory to the name that
`neoment-media--file-name' gives for MXC and NAME plus the extension of
its detected type, and the copy is passed to OPENER with the readable
:filename NAME plus that extension.  An empty NAME is replaced by
\"image\".  OPENER is called with the path and the attachment plist;
it defaults to `neoment-media--call-handler'."
  (let* ((base (and name (neoment-media--cap-stem (neoment-media-sanitize name))))
         (base (if (or (null base) (string-empty-p base)) "image" base))
         mimetype filename target)
    (condition-case err
        (let ((detected (neoment-media--image-type-and-extension cache)))
          (setq mimetype (car detected)
                filename (concat base (cdr detected))
                target (expand-file-name (neoment-media--file-name mxc filename)
                                         (neoment-storage-media-dir)))
          (with-file-modes #o600
            (copy-file cache target t))
          (neoment-storage--set-private-modes target #o600))
      (error
       (neoment-notify--error
        (concat "Error fetching attachment: " (error-message-string err)))
       (setq target nil)))
    (when target
      (funcall
       (or opener #'neoment-media--call-handler)
       target
       (list :type 'image :mimetype mimetype
             :url (neoment-events-mxc-to-url mxc) :mxc-url mxc
             :filename filename :origin origin)))))

(defun neoment-media-open-image (mxc name origin &optional opener)
  "Open the mxc:// image MXC (an avatar, emoticon or reaction) as NAME.
The image is downloaded through the image cache, its type is detected
from its content and a copy named NAME plus the matching extension is
passed to OPENER with ORIGIN.  OPENER is called with the path and the
attachment plist; it defaults to `neoment-media--call-handler', which
calls `neoment-on-open-attachment-function'."
  (neoment-media-image-file
   mxc
   (lambda (result)
     (if (plist-get result :error)
         (neoment-notify--error
          (concat "Error fetching attachment: "
                  (neoment-http-error-message (plist-get result :error))))
       (neoment-media--open-image-file
        (plist-get result :ok) mxc name origin opener)))))

(defconst neoment-media--max-body-file-name-length 100
  "Longest message body that is used as an attachment file name.")

(defun neoment-media-attachment-file-name (attachment body)
  "Return a file name for ATTACHMENT of a message whose body is BODY.
This is the attachment's filename, else BODY when it looks like a file
name, else \"attachment\" with an extension from the mimetype.  Any
directory part is dropped, so the result is a bare file name."
  (let ((filename (and (stringp (plist-get attachment :filename))
                       (file-name-nondirectory (plist-get attachment :filename)))))
    (cond
     ((and filename (not (member filename '("" "." "..")))) filename)
     ((and (stringp body)
           (<= (length body) neoment-media--max-body-file-name-length)
           (not (string-match-p "[\n/\\:\0]" body))
           (string-match-p
            "[^.]\\.[[:alnum:]]*[[:alpha:]][[:alnum:]]*\\'" body)
           (string-match-p "\\.[[:alnum:]]\\{1,10\\}\\'" body))
      body)
     (t (concat "attachment"
                (or (neoment-media--mimetype-extension (plist-get attachment :mimetype))
                    ""))))))

(defun neoment-media--attachment-file-name (message)
  "Return the name MESSAGE's attachment is downloaded as.
The media file name adds a hash, see `neoment-media--file-name'."
  (neoment-media-attachment-file-name (neoment-message-attachment message)
                                      (neoment-message-content message)))

(defun neoment-media--fetch-attachment (message attachment opener)
  "Download ATTACHMENT of MESSAGE and pass it to OPENER.
OPENER is called with the downloaded path and ATTACHMENT with :origin
\='message added.  A download error is shown and OPENER is not called."
  (let ((filename (or (plist-get attachment :filename) "attachment")))
    (neoment-notify--message (format "Fetching attachment %s..." filename))
    (neoment-media--download-attachment
     attachment (neoment-media--attachment-file-name message)
     (lambda (result)
       (if (plist-get result :error)
           (neoment-notify--error
            (concat "Error fetching attachment: "
                    (neoment-http-error-message (plist-get result :error))))
         (funcall opener (plist-get result :ok)
                  (append (list :origin 'message) attachment)))))))

;;;; Links of a message

(defun neoment-media--with-message-link (function &optional filter prompt
                                                  busy-message no-link-message)
  "Call FUNCTION with a link of the message at point.
The link is chosen with `neoment-media--choose-link', with PROMPT and
BUSY-MESSAGE.  FILTER, when non-nil, is a function of a URL that keeps
only the links it accepts.  Without links, show NO-LINK-MESSAGE, by
default \"No link or attachment on this message\"."
  (let ((links (neoment-media--message-links)))
    (when filter
      (setq links (seq-filter (lambda (link) (funcall filter (car link))) links)))
    (if (null links)
        (neoment-notify--message
         (or no-link-message "No link or attachment on this message"))
      (let ((url (neoment-media--choose-link links prompt busy-message)))
        (when url (funcall function url))))))

(defun neoment-media--message-block ()
  "Return (START . END) of the lines of the message at point, or nil.
These are the contiguous lines whose `neoment-message' key is the one
of the current line."
  (let ((key (get-text-property (line-beginning-position) 'neoment-message)))
    (when key
      (save-excursion
        (let (start)
          (beginning-of-line)
          (while (and (not (bobp))
                      (equal (get-text-property (line-beginning-position 0)
                                                'neoment-message)
                             key))
            (forward-line -1))
          (setq start (point))
          (while (and (zerop (forward-line 1))
                      (not (eobp))
                      (equal (get-text-property (point) 'neoment-message) key)))
          (cons start (point)))))))

(defun neoment-media--link-text (start end)
  "Return the visible link text between START and END, trimmed.
Characters hidden as markup are left out, whether markup is shown or not."
  (let ((pos start) (parts nil))
    (while (< pos end)
      (let ((next (next-single-property-change pos 'invisible nil end)))
        (unless (eq (get-text-property pos 'invisible) 'neoment-markup)
          (push (buffer-substring-no-properties pos next) parts))
        (setq pos next)))
    (string-trim (apply #'concat (nreverse parts)))))

(defun neoment-media--message-links ()
  "Return the links of the message at point as (URL . TEXT) pairs.
They are read from the rendered lines of the message, in order.
Spoilers, emoticons, mentions, `mxc://' URLs and the links of the reply
quote are left out.  A URL seen before is dropped."
  (let ((block (neoment-media--message-block))
        (links nil))
    (when block
      (let ((pos (car block)) (end (cdr block)))
        (while (< pos end)
          (let ((next (next-single-property-change pos 'neoment-link nil end))
                (url (get-text-property pos 'neoment-link)))
            (when (and (neoment-room--candidate-link-p pos)
                       (not (assoc url links)))
              (push (cons (substring-no-properties url)
                          (neoment-media--link-text pos next))
                    links))
            (setq pos next)))))
    (nreverse links)))

(defun neoment-media--choose-link (links &optional prompt busy-message)
  "Return the URL of one of LINKS, a list of (URL . TEXT), or nil.
One link is returned without asking.  With several, the user chooses
with `completing-read' and PROMPT (default \"Open link: \"), in the
order of LINKS.  When the minibuffer is already in use, nothing is
asked, BUSY-MESSAGE (default \"Open link cancelled: minibuffer is
busy\") is shown and nil is returned."
  (cond
   ((null links) nil)
   ((null (cdr links)) (car (car links)))
   ((active-minibuffer-window)
    (neoment-notify--message
     (or busy-message "Open link cancelled: minibuffer is busy"))
    nil)
   (t
    (let* ((candidates
            (mapcar (lambda (link)
                      (let ((url (car link)) (text (cdr link)))
                        (cons (if (or (string-empty-p text) (equal text url))
                                  url
                                (concat text " — " url))
                              url)))
                    links))
           (collection
            (lambda (string pred action)
              (if (eq action 'metadata)
                  '(metadata (display-sort-function . identity)
                             (cycle-sort-function . identity))
                (complete-with-action action candidates string pred))))
           (choice (completing-read (or prompt "Open link: ") collection nil t)))
      (cdr (assoc choice candidates))))))

(declare-function neoment-permalink-open "neoment-permalink" (url))

(defun neoment-media--browse (url)
  "Open URL in Neoment when it is a Matrix permalink, else in a browser.
Permalinks open in Neoment only while `neoment-open-permalinks-in-emacs'
is non-nil, see `neoment-permalink-open'."
  (unless (and neoment-open-permalinks-in-emacs
               (require 'neoment-permalink nil t)
               (neoment-permalink-open url))
    (browse-url url)))

(defun neoment-room-open-attachment ()
  "Open the link, attachment, emoticon or reaction under the cursor.
A spoiler link shows its content instead.  Elsewhere on a message
without an attachment, its only link is opened, or the user chooses
one of its links.  A Matrix permalink opens in Neoment, see
`neoment-open-permalinks-in-emacs'."
  (interactive)
  (let ((link (get-text-property (point) 'neoment-link))
        (mxc (neoment-media--mxc-at-point)))
    (cond
     ((and link (get-text-property (point) 'neoment-spoiler))
      (neoment-notify--message link))
     ((and link (not (neoment-events-mxc-p link)))
      (neoment-media--browse link))
     (mxc
      (pcase-let ((`(,url ,title ,origin) mxc))
        (neoment-media-open-image url title origin)))
     (t
      (let* ((message (neoment-room-message-at-point))
             (attachment (and message (neoment-message-attachment message))))
        (cond
         ((null message))
         ((null attachment)
          (neoment-media--with-message-link #'neoment-media--browse))
         ((eq (plist-get attachment :type) 'location)
          (if (plist-get attachment :url)
              (neoment-media--call-handler (plist-get attachment :url)
                                           (append (list :origin 'message) attachment))
            (neoment-notify--message "No URL for this location attachment")))
         (t
          (neoment-media--fetch-attachment
           message attachment
           (lambda (path attachment)
             (neoment-notify--message
              (format "Opening attachment %s..."
                      (or (plist-get attachment :filename) "attachment")))
             (neoment-media--call-handler path attachment))))))))))

;;;; Open with a chosen program

(declare-function dired-guess-shell-command "dired-aux" (prompt files))
(declare-function dired-do-async-shell-command "dired-aux"
                  (command &optional arg file-list))

(defun neoment-media--run-with (target name opening)
  "Ask for a shell command and run it on TARGET, like Dired's `&'.
NAME is shown in the prompt and OPENING is shown before the command
runs.  The suggestions, history and command substitution are Dired's.
An empty command runs nothing.  When the minibuffer is already in use,
nothing is asked."
  (if (active-minibuffer-window)
      (neoment-notify--message "Open with cancelled: minibuffer is busy")
    (require 'dired-aux)
    ;; Both the guess (which may run `xdg-mime') and the command run in
    ;; the media directory, never in the current buffer's directory.
    (let* ((default-directory (neoment-storage-media-dir))
           (command (dired-guess-shell-command
                     (format "Open %s with: " name) (list target))))
      (unless (or (null command) (string-blank-p command))
        (neoment-notify--message opening)
        (dired-do-async-shell-command command nil (list target))))))

(defun neoment-media--open-with (path attachment)
  "Ask for a shell command and run it on PATH, like Dired's `&'.
ATTACHMENT names the file in the prompt with its :filename, else the
base name of PATH.  See `neoment-media--run-with'."
  (let ((filename (or (plist-get attachment :filename)
                      (file-name-nondirectory path))))
    (neoment-media--run-with path filename
                             (format "Opening attachment %s..." filename))))

(defun neoment-media--open-url-with (url)
  "Ask for a shell command and run it on URL, like Dired's `&'.
Nothing is downloaded.  See `neoment-media--run-with'."
  (neoment-media--run-with url url "Opening URL..."))

(defun neoment-room-open-attachment-with ()
  "Open the link, attachment, emoticon or reaction at point with a program.
The file is fetched as `neoment-room-open-attachment' does, then a shell
command is asked for as Dired's `&' does and run on the file.  A link
is passed as a URL; elsewhere on a message without an attachment, one
of its links is chosen as `neoment-room-open-attachment' does."
  (interactive)
  (let ((link (get-text-property (point) 'neoment-link))
        (mxc (neoment-media--mxc-at-point)))
    (cond
     ((and link (get-text-property (point) 'neoment-spoiler))
      (neoment-notify--message "No file to open here"))
     ((and link (not (neoment-events-mxc-p link)))
      (neoment-media--open-url-with link))
     (mxc
      (pcase-let ((`(,url ,title ,origin) mxc))
        (neoment-media-open-image url title origin #'neoment-media--open-with)))
     (t
      (let* ((message (neoment-room-message-at-point))
             (attachment (and message (neoment-message-attachment message))))
        (cond
         ((null message))
         ((null attachment)
          (neoment-media--with-message-link #'neoment-media--open-url-with))
         ((eq (plist-get attachment :type) 'location)
          (neoment-notify--message "No file to open here"))
         (t
          (neoment-media--fetch-attachment
           message attachment #'neoment-media--open-with))))))))

(defvar-local neoment-media--image-buffer-path nil
  "File shown by a `neoment-media--show-image-buffer' buffer.")

(defun neoment-media--show-image-buffer (path filename)
  "Show the image file PATH in an `image-mode' buffer named after FILENAME.
The buffer already showing PATH is reused; another image with the same
FILENAME gets a buffer of its own.  Return the buffer."
  (let ((buffer (seq-find (lambda (b)
                            (equal (buffer-local-value 'neoment-media--image-buffer-path b)
                                   path))
                          (buffer-list))))
    (unless buffer
      (setq buffer (generate-new-buffer (format "*neoment-image: %s*" filename)))
      (with-current-buffer buffer
        (set-buffer-multibyte nil)
        (insert-file-contents-literally path)
        (setq default-directory (file-name-as-directory (neoment-storage-media-dir)))
        (image-mode)
        (setq neoment-media--image-buffer-path path)))
    (pop-to-buffer buffer)
    buffer))

(defun neoment-room-image-open ()
  "Open the full image under the cursor in an `image-mode' buffer.
Video and location thumbnails are opened as attachments instead."
  (interactive)
  (let* ((message (neoment-room-message-at-point))
         (attachment (and message (neoment-message-attachment message))))
    (cond
     ((null message))
     ((not (eq (plist-get attachment :type) 'image))
      (neoment-room-open-attachment))
     (t
      (let ((filename (or (plist-get attachment :filename) "image")))
        (neoment-media--download-attachment
         attachment (neoment-media--attachment-file-name message)
         (lambda (result)
           (if (plist-get result :error)
               (neoment-notify--error
                (concat "Error fetching attachment: "
                        (neoment-http-error-message (plist-get result :error))))
             (neoment-media--show-image-buffer (plist-get result :ok) filename)))))))))

(defun neoment-media-free-name (path)
  "Return PATH, or the first free \"name(N).ext\" next to it."
  (if (not (file-exists-p path))
      path
    (let* ((dir (file-name-directory path))
           (base (file-name-sans-extension (file-name-nondirectory path)))
           (ext (file-name-extension path t))
           (n 1)
           candidate)
      (while (file-exists-p (setq candidate (expand-file-name (format "%s(%d)%s" base n ext) dir)))
        (cl-incf n))
      candidate)))

(defun neoment-media-save-target (input filename)
  "Return the path where to save FILENAME given the user INPUT, or nil.
A directory gets FILENAME appended.  An existing file is overwritten
only when the user agrees, otherwise a free name is picked."
  (let* ((path (expand-file-name input)))
    (when (or (file-directory-p path) (string-suffix-p "/" input))
      (setq path (expand-file-name filename path)))
    (if (and (file-exists-p path) (not (y-or-n-p (concat "File exists." " Overwrite? "))))
        (neoment-media-free-name path)
      path)))

(defun neoment-room-save-attachment ()
  "Save the attachment of the message under the cursor."
  (interactive)
  (let* ((message (neoment-room-message-at-point))
         (attachment (and message (neoment-message-attachment message))))
    (cond
     ((null message))
     ((or (null attachment) (null (plist-get attachment :mxc-url)))
      (neoment-notify--message "No attachment on this message"))
     (t
      (let* ((filename (neoment-media-attachment-file-name
                        attachment (neoment-message-content message)))
             (input (read-file-name "Save attachment to: " nil "" nil filename)))
        (if (string-empty-p input)
            (neoment-notify--message "Save location not provided")
          (let ((target (neoment-media-save-target input filename)))
            (neoment-media--download-attachment
             attachment (neoment-media--attachment-file-name message)
             (lambda (result)
               (if (plist-get result :error)
                   (neoment-notify--error
                    (concat "Error fetching attachment: "
                            (neoment-http-error-message (plist-get result :error))))
                 ;; The media copy is 0600: a new saved file gets the
                 ;; user's default mode instead.  An existing one keeps
                 ;; its mode.
                 (let ((new (not (file-exists-p target))))
                   (copy-file (plist-get result :ok) target t)
                   (when new
                     (neoment-storage--set-private-modes
                      target (logand #o666 (default-file-modes)))))
                 (neoment-notify--message (concat "Attachment saved to " target))))))))))))

;;;; Upload

(defun neoment-media-mimetype (file)
  "Return the mime type of FILE."
  (or (mailcap-file-name-to-mime-type file)
      (let ((out (neoment-media--file-tool-mimetype file)))
        (and out (string-match-p "/" out) out))
      "application/octet-stream"))

(defun neoment-media-upload (file callback &optional mimetype send-function)
  "Upload FILE and call CALLBACK with (:ok ATTACHMENT) or (:error ERR).
MIMETYPE, when non-nil, is the `Content-Type' sent and the :mimetype
of ATTACHMENT; otherwise it is guessed with `neoment-media-mimetype'.
SEND-FUNCTION is as in `neoment-api-request'."
  (let ((mimetype (or mimetype (neoment-media-mimetype file)))
        (filename (file-name-nondirectory file)))
    (neoment-api-request
     'post "/_matrix/media/v3/upload"
     :query `((filename . ,filename))
     :body-file file :content-type mimetype
     :send-function (or send-function #'funcall)
     :callback
     (lambda (result)
       (funcall callback
                (if (plist-get result :error)
                    result
                  (list :ok (list :filename filename
                                  :url (alist-get 'content_uri (plist-get result :ok))
                                  :mimetype mimetype
                                  :size (file-attribute-size (file-attributes file))))))))))

(defun neoment-media--upload-encrypted (file callback)
  "Upload FILE, which holds a ciphertext, and call CALLBACK with the result.
Nothing tells the server what FILE is, unlike `neoment-media-upload'."
  (neoment-api-request
   'post "/_matrix/media/v3/upload"
   :body-file file :content-type "application/octet-stream"
   :callback callback))

(defvar neoment-media--temporary-files nil
  "The files made for uploads that did not end yet.")

(defun neoment-media--delete-temporary-file (file)
  "Delete FILE, which was made for an upload, now that this ended."
  (setq neoment-media--temporary-files (delete file neoment-media--temporary-files))
  (ignore-errors (delete-file file)))

(defun neoment-media--delete-temporary-files ()
  "Delete the files of all uploads, whose callbacks will never run."
  (mapc #'neoment-media--delete-temporary-file
        (copy-sequence neoment-media--temporary-files)))

(defun neoment-media--delete-temporary-files-at-exit ()
  "Delete the files of all uploads before Emacs exits.
The encryption helper is stopped first, since it could still write one."
  (when neoment-media--temporary-files
    (condition-case nil (neoment-crypto-stop) ((error quit) nil))
    (neoment-media--delete-temporary-files)))

;; After `neoment-crypto-stop', as for the downloads.
(add-hook 'neoment-http-shutdown-hook #'neoment-media--delete-temporary-files 50)
(add-hook 'neoment-client-reset-hook #'neoment-media--delete-temporary-files 50)
(add-hook 'kill-emacs-hook #'neoment-media--delete-temporary-files-at-exit)

(defun neoment-media--call-or-fail (fail function)
  "Call FUNCTION, and FAIL with a result when it signals an error or a quit."
  (condition-case err
      (funcall function)
    ((error quit)
     (funcall fail (list :error (list :error (error-message-string err)))))))

(defun neoment-media--encrypt-and-upload (file room callback)
  "Encrypt FILE and upload the ciphertext for a message to ROOM.
CALLBACK is called with (:ok ATTACHMENT) or (:error ERR).  ATTACHMENT has
the name, type and size of FILE.  FILE itself is never uploaded, and the
ciphertext is deleted before CALLBACK is called."
  (let* ((attachment (list :filename (file-name-nondirectory file)
                           :mimetype (neoment-media-mimetype file)
                           :size (file-attribute-size (file-attributes file))))
         (target (make-temp-name
                  (expand-file-name "neoment-upload-" temporary-file-directory)))
         (end (lambda (result)
                (neoment-media--delete-temporary-file target)
                (funcall callback result)))
         ;; Call FUNCTION with the value of RESULT while ROOM is joined.
         (next (lambda (function result)
                 (cond
                  ((not (eq room (neoment-has-room (neoment-room-id room))))
                   (funcall end '(:error "You are not in this room")))
                  ((plist-get result :error) (funcall end result))
                  (t (funcall function (plist-get result :ok))))))
         (uploaded
          (lambda (key answer)
            (pcase-let ((`(,url . ,encryption)
                         (and (neoment-json--alist-p key)
                              (neoment-events--media-source
                               `((file . ((url . ,(neoment-json-get answer 'content_uri))
                                          ,@key)))
                               'url 'file))))
              (funcall end (if encryption
                               (list :ok `(,@attachment :url ,url :encryption ,encryption))
                             '(:error (:error "The encrypted file is not usable")))))))
         (encrypted
          (lambda (answer)
            (neoment-media--call-or-fail
             end
             (lambda ()
               (neoment-media--upload-encrypted
                target (apply-partially
                        next (apply-partially uploaded (neoment-json-get answer 'file)))))))))
    (push target neoment-media--temporary-files)
    ;; After a quit, the helper could still create the target.
    (let ((inhibit-quit t))
      (neoment-media--call-or-fail
       end (lambda ()
             (neoment-encrypt-file file target (apply-partially next encrypted)))))))

(defun neoment-media--upload-and-compose (file room-id thread-root-id
                                               &optional window temporary)
  "Upload FILE and open a compose buffer for ROOM-ID with it.
THREAD-ROOT-ID is the thread; WINDOW is the room window.  FILE is
uploaded as it is only when `neoment-api-check-can-send' allows ROOM-ID.
When the room is encrypted, also when that is only known once the request
is really sent or FILE is uploaded, the ciphertext of FILE is uploaded
instead.  Any other refusal, or a failure, is shown as an error, and no
compose buffer opens.  A TEMPORARY file is deleted when this ends."
  (let* ((room (neoment-has-room room-id))
         (ended nil)
         (end
          (lambda (result)
            (unless ended
              (setq ended t)
              (when temporary (neoment-media--delete-temporary-file file))
              (let ((err (plist-get result :error)))
                (cond
                 ;; A refusal.
                 ((stringp err) (neoment-notify--error err))
                 (err (neoment-notify--error (concat "Error uploading file: "
                                                     (neoment-http-error-message err))))
                 (t
                  (require 'neoment-compose)
                  (when (window-live-p window) (select-window window))
                  (neoment-compose-open room-id :thread-root-id thread-root-id
                                        :attachment (plist-get result :ok))))))))
         (refuse
          (lambda (refusal)
            (let ((refusal (if (equal refusal neoment-encrypted-room-message)
                               (neoment-encrypt-refusal room)
                             refusal)))
              (cond
               (ended nil)
               (refusal (funcall end (list :error refusal)))
               (t (neoment-media--call-or-fail
                   end (lambda () (neoment-media--encrypt-and-upload file room end)))))))))
    (neoment-media--call-or-fail
     end
     (lambda ()
       (neoment-api-check-can-send
        room-id
        (lambda (refusal)
          (if refusal
              (funcall refuse refusal)
            (neoment-media--call-or-fail
             end
             (lambda ()
               (neoment-media-upload
                file
                (lambda (result)
                  (if-let* (((not (plist-get result :error)))
                            (refusal (neoment-api-send-refusal room-id room)))
                      (funcall refuse refusal)
                    (funcall end result)))
                nil
                (neoment-api-send-guard room-id refuse)))))))))))

(defun neoment-room-upload ()
  "Upload a file and compose a message with it."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (when (neoment-room--ensure-can-post neoment--room-id)
    (let ((file (expand-file-name (read-file-name "Enter file path: " nil nil t))))
      (if (not (file-regular-p file))
          (neoment-notify--error (concat "File does not exist: " file))
        (neoment-media--upload-and-compose file neoment--room-id neoment--thread-root-id
                                           (selected-window))))))

;;;; Clipboard

(defun neoment-media--run (program &rest args)
  "Run PROGRAM with ARGS.  Return (STATUS . OUTPUT)."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (let ((status (apply #'call-process program nil (list t nil) nil args)))
      (cons status (buffer-string)))))

(defun neoment-media--write-bytes (bytes file)
  "Write the unibyte string BYTES to FILE.  Return non-nil on success."
  (condition-case nil
      (let ((coding-system-for-write 'binary))
        (with-temp-file file
          (set-buffer-multibyte nil)
          (insert bytes))
        (> (file-attribute-size (file-attributes file)) 0))
    (error nil)))

(defun neoment-media-clipboard-png (file)
  "Save the clipboard image as PNG to FILE.
Return nil on success, or the error message."
  (let ((gui (and (display-graphic-p)
                  (ignore-errors (gui-get-selection 'CLIPBOARD 'image/png)))))
    (cond
     ((and (stringp gui) (> (length gui) 0))
      (if (neoment-media--write-bytes (if (multibyte-string-p gui) (encode-coding-string gui (quote binary)) gui) file)
          nil
        "Failed to save clipboard image to temporary file"))
     ((eq system-type 'darwin)
      (if (executable-find "pngpaste")
          (if (zerop (car (neoment-media--run "pngpaste" file)))
              nil
            "No image found in clipboard")
        (let ((out (decode-coding-string
                    (cdr (neoment-media--run "osascript" "-e"
                                             "get the clipboard as «class PNGf»"))
                    'utf-8)))
          (if (string-match "«data PNGf\\([0-9A-Fa-f]+\\)»" out)
              (if (neoment-media--write-bytes
                   (let ((hex (match-string 1 out)))
                     (apply #'unibyte-string
                            (cl-loop for i from 0 below (length hex) by 2
                                     collect (string-to-number (substring hex i (+ i 2)) 16))))
                   file)
                  nil
                "Failed to save clipboard image to temporary file")
            "No image found in clipboard"))))
     ((memq system-type '(gnu/linux berkeley-unix gnu/kfreebsd))
      (cond
       ((and (getenv "WAYLAND_DISPLAY") (executable-find "wl-paste"))
        (if (not (string-search "image/png" (cdr (neoment-media--run "wl-paste" "--list-types"))))
            "No image found in clipboard"
          (if (neoment-media--write-bytes
               (cdr (neoment-media--run "wl-paste" "--type" "image/png")) file)
              nil
            "Failed to save clipboard image to temporary file")))
       ((not (executable-find "xclip"))
        "The 'xclip' command is not available. Install with your package manager.")
       ((not (string-search "image/png" (cdr (neoment-media--run "xclip" "-selection" "clipboard"
                                                                 "-t" "TARGETS" "-o"))))
        "No image found in clipboard")
       ((neoment-media--write-bytes
         (cdr (neoment-media--run "xclip" "-selection" "clipboard" "-t" "image/png" "-o")) file)
        nil)
       (t "Failed to save clipboard image to temporary file")))
     ((eq system-type 'windows-nt)
      (let ((script (format "Add-Type -AssemblyName System.Windows.Forms; $i = [System.Windows.Forms.Clipboard]::GetImage(); if ($i -eq $null) { exit 1 }; $i.Save('%s', [System.Drawing.Imaging.ImageFormat]::Png)" file)))
        (if (zerop (car (neoment-media--run "powershell" "-NoProfile" "-Command" script)))
            nil
          "No image found in clipboard")))
     (t "Clipboard image upload not supported on this platform"))))

(defun neoment-room-upload-clipboard-image ()
  "Upload the clipboard image and compose a message with it."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (when (neoment-room--ensure-can-post neoment--room-id)
    (let ((file (make-temp-file "neoment-clipboard-" nil ".png"))
          (started nil))
      (push file neoment-media--temporary-files)
      (unwind-protect
          (if-let* ((error-message (neoment-media-clipboard-png file)))
              (neoment-notify--error error-message)
            (neoment-media--upload-and-compose file neoment--room-id neoment--thread-root-id
                                               (selected-window) t)
            (setq started t))
        (unless started (neoment-media--delete-temporary-file file))))))

;;;; Hover popups

(defvar neoment-media--popup nil
  "The popup or link URL shown, as (BUFFER POS OBJECT), or nil.
OBJECT is the reaction, emoticon or link property value at POS, or
\(:url-preview KEY AT) for the URL preview of the message KEY, AT being
the reaction, emoticon or link value at point when it was shown.")

(defvar neoment-media--last-echo nil
  "Text Neoment last showed in the echo area for a popup or link, or nil.")

(defvar neoment-media--popup-image nil
  "The animated image shown in the popup, or nil.")

(defun neoment-media--stop-popup-animation ()
  "Stop the animation of the popup image, if any."
  (when neoment-media--popup-image
    (let ((timer (image-animate-timer neoment-media--popup-image)))
      (when (timerp timer)
        (cancel-timer timer)))
    (setq neoment-media--popup-image nil)))

(defconst neoment-media--posframe-buffer " *neoment-popup*"
  "Buffer of the posframe popup.")

(defun neoment-media-popup-text (props)
  "Return the popup text for the text PROPS at point, or nil.
Reaction senders are named as in the current buffer's room."
  (let ((reaction (plist-get props 'neoment-reaction))
        (emoticon (plist-get props 'neoment-emoticon)))
    (cond
     (reaction
      (require 'neoment-emoji)
      (let* ((key (plist-get reaction :key))
             (shortcode (plist-get reaction :shortcode))
             (title (cond
                     ((not (neoment-events-mxc-p key)) (or (neoment-emoji-label key) key))
                     (shortcode (neoment-room--shortcode-label shortcode))
                     (t "Custom emoji"))))
        (concat (propertize title 'face 'bold)
                "\n\n"
                (let ((room-id (let ((room (neoment-room--buffer-room)))
                                 (and room (neoment-room-id room)))))
                  (mapconcat (lambda (id) (neoment-display-name id room-id))
                             (plist-get reaction :senders) "\n")))))
     (emoticon
      (propertize (plist-get emoticon :title) 'face 'bold)))))

(defun neoment-media-link-echo-text (props)
  "Return the URL to show in the echo area for the text PROPS at point, or nil.
Spoilers return nil so that their hidden text is never shown, and
emoticons return nil because they have their own popup."
  (unless (or (plist-get props 'neoment-spoiler)
              (plist-get props 'neoment-emoticon))
    (plist-get props 'neoment-link)))

(defun neoment-media-shutdown ()
  "Delete the mpv process and the popup buffers.
Failed reaction images are forgotten, so the next session tries again."
  (setq neoment-media--last-echo nil
        neoment-media--popup nil)
  (clrhash neoment-media--failed-reaction-images)
  (neoment-media--stop-popup-animation)
  (dolist (process (process-list))
    (when (string-prefix-p "neoment-mpv" (process-name process))
      (delete-process process)))
  (dolist (name (list "*neoment-mpv*" neoment-media--posframe-buffer))
    (when-let* ((buffer (get-buffer name)))
      (kill-buffer buffer))))

(defun neoment-media--hide-popup ()
  "Hide the popup, stop its animation and forget what it showed."
  (setq neoment-media--popup nil)
  (neoment-media--stop-popup-animation)
  (when (and (featurep 'posframe) (get-buffer neoment-media--posframe-buffer))
    (posframe-hide neoment-media--posframe-buffer)))

(defun neoment-media--popup-hidehandler (_info)
  "Return non-nil to hide the posframe after a switch to another buffer.
The popup state is forgotten too, so coming back shows the popup again."
  (unless (eq (current-buffer) (car neoment-media--popup))
    (setq neoment-media--popup nil)
    (neoment-media--stop-popup-animation)
    t))

(defun neoment-media--popup-object (pos)
  "Return the reaction, emoticon or link property value at POS, or nil."
  (or (get-text-property pos 'neoment-reaction)
      (get-text-property pos 'neoment-emoticon)
      (get-text-property pos 'neoment-link)))

(defun neoment-media--popup-current-p (buffer pos)
  "Return non-nil if the popup shown for POS in BUFFER is still wanted.
BUFFER must be shown in the selected window, with point still on the
reaction, emoticon or link the popup was shown for."
  (and (buffer-live-p buffer)
       (eq (window-buffer) buffer)
       (eq (car neoment-media--popup) buffer)
       (eql (nth 1 neoment-media--popup) pos)
       (with-current-buffer buffer
         (eq (neoment-media--popup-object (window-point))
             (nth 2 neoment-media--popup)))))

(defun neoment-media--echo (text)
  "Show TEXT in the echo area unless that would hide another message.
TEXT is not logged to *Messages*, and is not shown while the minibuffer
is active or while the echo area holds a message that Neoment did not
show, such as the message of the command that moved point."
  (unless (active-minibuffer-window)
    (let ((current (current-message)))
      (when (or (null current) (equal current neoment-media--last-echo))
        (let ((message-log-max nil))
          (message "%s" text))
        (setq neoment-media--last-echo text)))))

(defun neoment-media--show-popup (buffer pos)
  "Show the popup for POS in BUFFER if point is still there.
Reactions and emoticons get a posframe popup in GUI frames and the
echo area otherwise.  On a link, the echo area shows its URL; spoilers
show nothing.  Echo-area text goes through `neoment-media--echo'."
  (when (and (buffer-live-p buffer) (eq buffer (current-buffer)) (= (point) pos))
    (let* ((props (text-properties-at pos))
           (text (neoment-media-popup-text props))
           (url (and (not text) (neoment-media-link-echo-text props))))
      (when (or url text)
        (setq neoment-media--popup (list buffer pos (neoment-media--popup-object pos))))
      (when url
        (neoment-media--echo url))
      (when text
        (if (and (display-graphic-p) (require 'posframe nil t))
            (let ((mxc (or (plist-get (plist-get props 'neoment-emoticon) :url)
                           (let ((key (plist-get (plist-get props 'neoment-reaction) :key)))
                             (and (neoment-events-mxc-p key) key))))
                  (args (list :position pos :border-width 1 :internal-border-width 1
                              :hidehandler #'neoment-media--popup-hidehandler)))
              (apply #'posframe-show neoment-media--posframe-buffer :string text args)
              (when (and (neoment-events-mxc-p mxc)
                         (not (gethash mxc neoment-media--failed-reaction-images)))
                (neoment-media-image-file
                 mxc (lambda (result)
                       ;; The HTTP backend may call this in its own buffer.
                       (when (and (plist-get result :ok)
                                  (neoment-media--popup-current-p buffer pos))
                         (with-current-buffer buffer
                           (let ((image (ignore-errors
                                          (create-image (plist-get result :ok) nil nil
                                                        :max-height (* 8 (frame-char-height))))))
                             (when image
                               (neoment-media--stop-popup-animation)
                               (when (and (fboundp 'image-animate)
                                          (image-multi-frame-p image))
                                 (setq neoment-media--popup-image image)
                                 (image-animate image 0 t))
                               (apply #'posframe-show neoment-media--posframe-buffer
                                      :string (concat text "\n" (propertize " " 'display image))
                                      args)))))))))
          (neoment-media--echo text))))))

(defun neoment-media--post-command ()
  "Hide the popup when point left it, and show the one at point at once.
Nothing changes while point stays on the reaction, emoticon or link
the popup was shown for, in the same buffer, or for a URL preview on
the message it was shown for, see `neoment-media--url-preview-popup-p'.
Plain text costs only a
few property lookups.  Nothing is shown while more input is pending or
a keyboard macro runs, and an error while showing is reported instead
of removing this function from the hook."
  (let ((object (neoment-media--popup-object (point))))
    (unless (or (and object
                     (eq (car neoment-media--popup) (current-buffer))
                     (eq (nth 2 neoment-media--popup) object))
                ;; A URL preview stays while point is on its message.
                (neoment-media--url-preview-popup-p))
      (when neoment-media--popup
        (neoment-media--hide-popup))
      (when (and object
                 (not executing-kbd-macro)
                 (not (input-pending-p)))
        (condition-case-unless-debug err
            (neoment-media--show-popup (current-buffer) (point))
          (error (message "neoment: popup failed: %s" (error-message-string err))))))))

;;;; URL previews

(defvar neoment-media--url-previews (make-hash-table :test 'equal)
  "Preview results of this session, keyed by URL.
A value is (:ok PLIST) or (:error ERR :permanent BOOL).  In memory
only: never written to disk.")

(defvar neoment-media--url-preview-requests (make-hash-table :test 'equal)
  "Callbacks waiting for each URL preview being requested.")

(defvar neoment-media--url-previews-unsupported nil
  "Non-nil when the homeserver answered that it has no URL previews.")

(defvar neoment-media--encryption-failures (make-hash-table :test 'equal)
  "Room ids whose encryption fetch for a preview failed, until the reset.
Automatic previews do not fetch the encryption of these rooms again; the
preview command still does.")

(defvar neoment-media--url-preview-generation 0
  "Counter bumped when the URL preview state is forgotten.
An answer to a request sent before is dropped.")

(defun neoment-media--forget-url-previews ()
  "Forget the URL previews, the requests in flight and what was learned.
That is the unsupported flag and the failed encryption fetches too.
Run on client reset and when Neoment quits, so nothing learned with one
account reaches another, and answers to older requests are dropped."
  (clrhash neoment-media--url-previews)
  (clrhash neoment-media--url-preview-requests)
  (clrhash neoment-media--encryption-failures)
  (setq neoment-media--url-previews-unsupported nil)
  (cl-incf neoment-media--url-preview-generation))

(add-hook 'neoment-client-reset-hook #'neoment-media--forget-url-previews)
(add-hook 'neoment-http-shutdown-hook #'neoment-media--forget-url-previews)

(defun neoment-media--url-previews-allowed (room callback)
  "Call CALLBACK with non-nil when the links of ROOM may be previewed.
See `neoment-room-url-previews-allowed-p'; an unknown encryption is
fetched first and counts as encrypted when the fetch fails.  The failure
is remembered in `neoment-media--encryption-failures'."
  (if neoment-url-previews-in-encrypted-rooms
      (funcall callback t)
    (neoment-api-with-room-encryption
     room (lambda (encryption)
            (if encryption
                (remhash (neoment-room-id room) neoment-media--encryption-failures)
              (puthash (neoment-room-id room) t neoment-media--encryption-failures))
            (funcall callback (neoment-room-url-previews-allowed-p room))))))

(defun neoment-media-url-previewable-p (url)
  "Return non-nil when URL may be sent to the homeserver for a preview.
Only `http' and `https' URLs with a host are, and never `matrix.to'
links, which name users, rooms and events."
  (and (stringp url)
       (let* ((parsed (ignore-errors (url-generic-parse-url url)))
              (type (and parsed (url-type parsed)))
              (host (and parsed (url-host parsed))))
         (and (stringp type) (member (downcase type) '("http" "https"))
              (string-match-p "\\`https?://" (downcase url))
              (stringp host) (not (string-empty-p host))
              (not (equal (downcase host) "matrix.to"))))))

(defconst neoment-media--html-entities
  '(("amp" . "&") ("lt" . "<") ("gt" . ">") ("quot" . "\"") ("apos" . "'")
    ("nbsp" . "\u00a0"))
  "Named HTML entities decoded in URL previews.")

(defconst neoment-media--html-entity-regexp
  "&\\(#[0-9]+\\|#[xX][0-9a-fA-F]+\\|[a-zA-Z]+\\);"
  "Regexp of an HTML entity.")

(defun neoment-media--decode-entity (entity)
  "Return the text of the HTML ENTITY, such as \"&amp;\", or ENTITY itself."
  (let ((name (substring entity 1 -1)))
    (if (string-prefix-p "#" name)
        (let ((code (if (memq (aref name 1) '(?x ?X))
                        (string-to-number (substring name 2) 16)
                      (string-to-number (substring name 1)))))
          (if (and (< 0 code #x110000) (not (<= #xd800 code #xdfff)))
              (string code)
            entity))
      (or (cdr (assoc name neoment-media--html-entities)) entity))))

(defun neoment-media--clean-preview-text (text)
  "Return TEXT with HTML entities decoded and whitespace collapsed, or nil.
Nil when nothing is left."
  (when (stringp text)
    (let* ((decoded (replace-regexp-in-string
                     neoment-media--html-entity-regexp
                     #'neoment-media--decode-entity text t t))
           (clean (string-trim
                   (replace-regexp-in-string "[ \t\n\r\f\v\u00a0]+" " " decoded))))
      (and (not (string-empty-p clean)) clean))))

(defun neoment-media--parse-url-preview (data)
  "Return the preview plist (:title :description :site :image) of DATA.
DATA is the parsed answer of the preview endpoint; every field is
optional."
  (cl-flet ((field (key)
              (and (consp data) (consp (car data))
                   (neoment-media--clean-preview-text (alist-get key data)))))
    (list :title (field 'og:title)
          :description (field 'og:description)
          :site (field 'og:site_name)
          :image (let ((image (and (consp data) (consp (car data))
                                   (alist-get 'og:image data))))
                   (and (stringp image) (not (string-empty-p image)) image)))))

(defun neoment-media--url-preview-unsupported-p (err)
  "Return non-nil when ERR says the homeserver has no URL previews.
That is errcode `M_UNRECOGNIZED', or 404 or 405 without errcode."
  (or (equal (plist-get err :errcode) "M_UNRECOGNIZED")
      (and (memql (plist-get err :status) '(404 405))
           (null (plist-get err :errcode)))))

(defun neoment-media-url-preview (url ts callback &optional force)
  "Get the homeserver's preview of URL, linked in a message sent at TS.
CALLBACK gets (:ok PLIST), with PLIST as `neoment-media--parse-url-preview'
returns, (:error ERR) or (:unsupported).  URLs that
`neoment-media-url-previewable-p' refuses are never sent.  Results are
cached for the session and concurrent requests for URL are merged.  A
cached transient failure is returned again unless FORCE is non-nil."
  (let ((cached (gethash url neoment-media--url-previews)))
    (cond
     ((not (neoment-media-url-previewable-p url))
      (funcall callback (list :error (list :error "This link cannot be previewed"))))
     (neoment-media--url-previews-unsupported
      (funcall callback (list :unsupported)))
     ((and cached (or (eq (car cached) :ok)
                      (plist-get cached :permanent)
                      (not force)))
      (funcall callback (if (eq (car cached) :ok)
                            cached
                          (list :error (plist-get cached :error)))))
     ((gethash url neoment-media--url-preview-requests)
      (push callback (gethash url neoment-media--url-preview-requests)))
     (t
      (puthash url (list callback) neoment-media--url-preview-requests)
      (let ((generation neoment-media--url-preview-generation))
        (neoment-api-request
         'get "/_matrix/client/v1/media/preview_url"
         :query `((url . ,url)
                  ,@(and (integerp ts) `((ts . ,(number-to-string ts)))))
         :callback
         (lambda (result)
           (when (= generation neoment-media--url-preview-generation)
             (let* ((callbacks (gethash url neoment-media--url-preview-requests))
                    (err (plist-get result :error))
                    (final
                     (cond
                      ((not err)
                       (list :ok (neoment-media--parse-url-preview
                                  (plist-get result :ok))))
                      ((neoment-media--url-preview-unsupported-p err)
                       (setq neoment-media--url-previews-unsupported t)
                       (list :unsupported))
                      (t (list :error err)))))
               (remhash url neoment-media--url-preview-requests)
               (pcase (car final)
                 (:ok (puthash url final neoment-media--url-previews))
                 (:error (puthash url (list :error err :permanent
                                            (neoment-media--permanent-failure-p err))
                                  neoment-media--url-previews)))
               (neoment-api--call-all callbacks final))))))))))

(defun neoment-media--cached-url-preview (url)
  "Return the cached preview plist of URL, or nil.  No request is sent."
  (let ((cached (gethash url neoment-media--url-previews)))
    (and (eq (car cached) :ok) (cadr cached))))

(setq neoment-room-url-preview-lookup-function #'neoment-media--cached-url-preview)

(defun neoment-media--url-preview-empty-p (preview)
  "Return non-nil when PREVIEW has nothing to show."
  (not (or (plist-get preview :title) (plist-get preview :description)
           (plist-get preview :site))))

(defun neoment-media-url-preview-text (url preview)
  "Return the text showing PREVIEW of URL.
The bold title, the description, then the site name and URL."
  (let ((title (plist-get preview :title))
        (description (plist-get preview :description))
        (site (plist-get preview :site)))
    (mapconcat #'identity
               (delq nil (list (and title (propertize title 'face 'bold))
                               description
                               (if site (concat site " — " url) url)))
               "\n")))

;;;;; Preview link command

(defun neoment-media--key-at-point ()
  "Return the message key of the current line, or nil."
  (get-text-property (line-beginning-position) 'neoment-message))

(defun neoment-media--preview-current-p (buffer key)
  "Return non-nil when BUFFER is selected with point on message KEY."
  (and (buffer-live-p buffer)
       (eq (window-buffer (selected-window)) buffer)
       (with-current-buffer buffer
         (save-excursion
           (goto-char (window-point (selected-window)))
           (equal (neoment-media--key-at-point) key)))))

(defun neoment-media--url-preview-popup-p ()
  "Return non-nil when the popup shows a URL preview of the message at point.
Point must be off any reaction, emoticon or link, or on the one point
was on when the preview was shown; another one gets its own popup."
  (let ((object (nth 2 neoment-media--popup)))
    (and (eq (car neoment-media--popup) (current-buffer))
         (eq (car-safe object) :url-preview)
         (equal (cadr object) (neoment-media--key-at-point))
         (let ((at (neoment-media--popup-object (point))))
           (or (null at) (eq at (nth 2 object)))))))

(defun neoment-media--show-url-preview (buffer key url preview)
  "Show PREVIEW of URL for message KEY of BUFFER, if still wanted.
Nothing is shown unless BUFFER is in the selected window with point on
KEY.  A GUI frame with posframe shows a popup near point; otherwise
the echo area shows it, unless the minibuffer is active.  An empty
PREVIEW says so."
  (when (neoment-media--preview-current-p buffer key)
    (with-current-buffer buffer
      (if (neoment-media--url-preview-empty-p preview)
          (unless (active-minibuffer-window)
            (neoment-notify--message (format "No preview available for %s" url)))
        (let ((text (neoment-media-url-preview-text url preview))
              (pos (window-point (selected-window))))
          (if (and (display-graphic-p) (require 'posframe nil t))
              (progn
                (neoment-media--hide-popup)
                (setq neoment-media--popup
                      (list buffer pos (list :url-preview key
                                             (neoment-media--popup-object pos))))
                (posframe-show neoment-media--posframe-buffer
                               :string text :position pos
                               :border-width 1 :internal-border-width 1
                               :hidehandler #'neoment-media--popup-hidehandler))
            (unless (active-minibuffer-window)
              (message "%s" text))))))))

(defun neoment-media--preview-url (buffer room key url ts)
  "Preview URL of message KEY (sent at TS) of ROOM, shown in BUFFER.
Previews are refused in rooms whose links may not be previewed, see
`neoment-media--url-previews-allowed'; when the encryption of ROOM
could not be fetched, that is said instead.  Messages are shown only
while point is still on KEY, see `neoment-media--preview-current-p',
and `Fetching preview...' not while the minibuffer is active."
  (neoment-media--url-previews-allowed
   room
   (lambda (allowed)
     (cond
      ((not allowed)
       (when (neoment-media--preview-current-p buffer key)
         (neoment-notify--message
          (if (neoment-room-encryption room)
              "URL previews are disabled in encrypted rooms"
            neoment-encryption-unknown-message))))
      (t
       (let ((sent nil))
         (neoment-media-url-preview
          url ts
          (lambda (result)
            (pcase (car result)
              (:ok (neoment-media--show-url-preview buffer key url (cadr result)))
              (:unsupported
               (when (neoment-media--preview-current-p buffer key)
                 (neoment-notify--message
                  "URL previews are not available on this homeserver")))
              (:error
               (when (neoment-media--preview-current-p buffer key)
                 (neoment-notify--error
                  (format "Failed to preview %s: %s" url
                          (neoment-http-error-message (cadr result))))))))
          t)
         (setq sent (gethash url neoment-media--url-preview-requests))
         (when (and sent
                    (neoment-media--preview-current-p buffer key)
                    (not (active-minibuffer-window)))
           (neoment-notify--message "Fetching preview..."))))))))

(defun neoment-room-preview-link ()
  "Show the homeserver's preview of a link of the message at point.
On a link, that link is previewed; a link that may not be previewed,
such as a `matrix.to' link, is refused.  Elsewhere on a message, its only
link is used, or the user chooses one of its links.  The title,
description and site of the page are shown in a popup near point in
GUI frames, or in the echo area.  Previews are not requested in
encrypted rooms unless `neoment-url-previews-in-encrypted-rooms' is
non-nil; see also `neoment-url-previews'."
  (interactive)
  (neoment-room--ensure-room-buffer)
  (let* ((raw (and (not (get-text-property (point) 'neoment-emoticon))
                   (not (get-text-property (point) 'neoment-spoiler))
                   (get-text-property (point) 'neoment-link)))
         (link (neoment-room--candidate-link-p (point)))
         (link (and link (neoment-media-url-previewable-p link)
                    (substring-no-properties link)))
         (message (neoment-room-message-at-point))
         (room (neoment-room--buffer-room)))
    (cond
     ((or (null message) (null room)))
     ((and raw (not link))
      (neoment-notify--message "This link cannot be previewed"))
     (neoment-media--url-previews-unsupported
      (neoment-notify--message "URL previews are not available on this homeserver"))
     ((and (or (eq (neoment-room-encryption room) 'encrypted)
               (neoment-message-encrypted message))
           (not neoment-url-previews-in-encrypted-rooms))
      (neoment-notify--message "URL previews are disabled in encrypted rooms"))
     (t
      (let ((buffer (current-buffer))
            (key (neoment-media--key-at-point))
            (ts (neoment-message-timestamp message)))
        (if link
            (neoment-media--preview-url buffer room key link ts)
          (neoment-media--with-message-link
           (lambda (url) (neoment-media--preview-url buffer room key url ts))
           #'neoment-media-url-previewable-p
           "Preview link: " "Preview link cancelled: minibuffer is busy"
           "No link on this message")))))))

;;;;; Automatic previews

(defconst neoment-media--url-preview-delay 0.3
  "Seconds of quiet before the links near the windows are previewed.")

(defconst neoment-media--url-preview-max-in-flight 4
  "Most automatic preview requests in flight per buffer.")

(defvar-local neoment-media--url-preview-timer nil
  "Timer of the next automatic preview scan of the buffer, or nil.")

(defvar-local neoment-media--url-preview-in-flight nil
  "Automatic preview requests of the buffer in flight, as (URL . GENERATION).")

(defun neoment-media--schedule-url-previews (buffer)
  "Scan BUFFER for links to preview once Emacs is quiet.
A scan already scheduled is moved later, so scrolling causes one scan
when it stops."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when (timerp neoment-media--url-preview-timer)
        (cancel-timer neoment-media--url-preview-timer))
      (setq neoment-media--url-preview-timer
            (if (current-idle-time)
                (run-with-timer neoment-media--url-preview-delay nil
                                #'neoment-media--request-url-previews buffer)
              (run-with-idle-timer neoment-media--url-preview-delay nil
                                   #'neoment-media--request-url-previews buffer))))))

(defun neoment-media--url-previews-scrolled (window _start)
  "Schedule a preview scan of the buffer of WINDOW, which scrolled."
  (when neoment-url-previews
    (neoment-media--schedule-url-previews (window-buffer window))))

(defun neoment-media-add-url-previews ()
  "Set up the automatic previews of the current room buffer after a render.
With `neoment-url-previews' on, the links of the messages near its
windows are previewed soon; scrolling previews more."
  (when (and (eq major-mode 'neoment-room-mode) neoment--room-id)
    (add-hook 'window-scroll-functions #'neoment-media--url-previews-scrolled nil t)
    (when neoment-url-previews
      (neoment-media--schedule-url-previews (current-buffer)))))

(defun neoment-media--near-window-region (window)
  "Return (START . END) of the text in or within one window height of WINDOW."
  (let ((height (max 1 (window-body-height window))))
    (save-excursion
      (cons (progn (goto-char (window-start window))
                   (forward-line (- height))
                   (point))
            (progn (goto-char (or (window-end window t) (point-max)))
                   (forward-line height)
                   (point))))))

(defun neoment-media--url-preview-wanted (room)
  "Return (URL . TS) of the links to preview near the windows, in order.
They are the first `neoment-url-preview-max-per-message' links of each
message in or near a window showing the current buffer, as the preview
blocks use them, that are not cached nor requested.  Messages of ROOM
that are state, redacted or unsent, or show something encrypted while
that may not be previewed, are skipped."
  (let ((wanted nil)
        (seen (make-hash-table :test 'equal)))
    (dolist (window (get-buffer-window-list (current-buffer) nil t))
      (pcase-let ((`(,start . ,end) (neoment-media--near-window-region window)))
        (let ((pos start))
          (while (< pos end)
            (let* ((key (get-text-property pos 'neoment-message))
                   (next (or (next-single-property-change pos 'neoment-message nil end)
                             end)))
              (when (and key (not (gethash key seen)))
                (puthash key t seen)
                (let ((message (neoment-room-get-message room key)))
                  (when (and message
                             (not (neoment-message-is-state message))
                             (not (neoment-message-was-redacted message))
                             (not (neoment-echo-find key))
                             (neoment-room-url-previews-allowed-p room message))
                    (let* ((block (save-excursion
                                    (goto-char pos)
                                    (neoment-media--message-block)))
                           (urls (seq-take
                                  (neoment-room--url-preview-candidates
                                   (list (buffer-substring (car block) (cdr block)))
                                   #'neoment-media-url-previewable-p)
                                  (max 0 neoment-url-preview-max-per-message))))
                      (dolist (url urls)
                        (unless (or (gethash url neoment-media--url-previews)
                                    (gethash url neoment-media--url-preview-requests)
                                    (assoc url wanted))
                          (push (cons url (neoment-message-timestamp message))
                                wanted)))))))
              (setq pos next))))))
    (nreverse wanted)))

(defun neoment-media--request-url-previews (buffer)
  "Request the previews wanted near the windows of BUFFER.
At most `neoment-media--url-preview-max-in-flight' requests of BUFFER
are in flight; each answer with something to show re-renders the
buffers of the room, and each answer starts another scan.  Nothing is
done in a room of unknown encryption whose encryption fetch failed, see
`neoment-media--encryption-failures'."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (setq neoment-media--url-preview-timer nil)
      (let ((room (and neoment--room-id (neoment-has-room neoment--room-id))))
        (when (and neoment-url-previews room
                   (not neoment-media--url-previews-unsupported)
                   (get-buffer-window buffer t)
                   ;; A failed encryption fetch is not sent again on
                   ;; every render or scroll.
                   (or neoment-url-previews-in-encrypted-rooms
                       (neoment-room-encryption room)
                       (not (gethash (neoment-room-id room)
                                     neoment-media--encryption-failures))))
          (neoment-media--url-previews-allowed
           room
           (lambda (allowed)
             (when (and allowed (buffer-live-p buffer))
               (with-current-buffer buffer
                 (neoment-media--send-url-previews buffer room))))))))))

(defun neoment-media--send-url-previews (buffer room)
  "Send the wanted preview requests of BUFFER, showing ROOM."
  (setq neoment-media--url-preview-in-flight
        (seq-filter (lambda (entry)
                      (= (cdr entry) neoment-media--url-preview-generation))
                    neoment-media--url-preview-in-flight))
  (let ((room-id (neoment-room-id room)))
    (dolist (entry (neoment-media--url-preview-wanted room))
      (when (< (length neoment-media--url-preview-in-flight)
               neoment-media--url-preview-max-in-flight)
        (let ((url (car entry)))
          (push (cons url neoment-media--url-preview-generation)
                neoment-media--url-preview-in-flight)
          (neoment-media-url-preview
           url (cdr entry)
           (lambda (result)
             (when (buffer-live-p buffer)
               (with-current-buffer buffer
                 (setq neoment-media--url-preview-in-flight
                       (seq-remove (lambda (e) (equal (car e) url))
                                   neoment-media--url-preview-in-flight))))
             (when (and (eq (car result) :ok)
                        (let ((preview (cadr result)))
                          (or (plist-get preview :title)
                              (plist-get preview :description))))
               (neoment-room-refresh room-id))
             (unless (eq (car result) :unsupported)
               (neoment-media--schedule-url-previews buffer)))))))))

(defun neoment-media--setup-room-buffer ()
  "Enable hover popups in the current room buffer."
  (add-hook 'post-command-hook #'neoment-media--post-command nil t))

(add-hook 'neoment-room-mode-hook #'neoment-media--setup-room-buffer)

(provide 'neoment-media)
;;; neoment-media.el ends here
