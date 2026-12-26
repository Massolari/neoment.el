;;; neoment-faces.el --- Faces for Neoment  -*- lexical-binding: t; -*-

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

;; Faces used by Neoment.  They inherit from standard faces so they
;; follow the theme.  The bubble border faces are computed from the
;; bubble content and default backgrounds, and recomputed whenever a
;; theme is enabled.

;;; Code:

(require 'cl-lib)
(require 'neoment-config)

;; Defined only in Emacs builds with window-system support.
(declare-function set-fontset-font "fontset.c")

(defgroup neoment-faces nil
  "Faces used by Neoment."
  :group 'neoment
  :group 'faces)

(defface neoment-rooms-title '((t :inherit (bold font-lock-function-name-face)))
  "Face for titles.")

(defface neoment-header-decoration '((t :inherit shadow))
  "Face for the lines around the room list title.")

(defface neoment-section-title '((t :inherit bold))
  "Face for section headers.")

(defface neoment-room-info-role '((t :inherit font-lock-keyword-face))
  "Face for the role labels of members in the room information buffer.")

(defface neoment-separator '((t :inherit font-lock-keyword-face))
  "Face for the unread marker line.")

(defface neoment-room-bar '((t :inherit neoment-comment :inverse-video t))
  "Face of the left fringe in room buffers, drawn as a bar beside the text.
It inherits the face of the date separator line, so both share a colour.")

(defface neoment-buffer-room '((t :inherit font-lock-keyword-face))
  "Face for rooms open in a buffer.")

(defface neoment-buffer-room-unread '((t :inherit (bold font-lock-keyword-face)))
  "Face for rooms open in a buffer with unread messages.")

(defface neoment-room-unread '((t :inherit bold))
  "Face for rooms with unread messages.")

(defface neoment-mention '((t :inherit highlight))
  "Face for mentions of other users.")

(defface neoment-mention-user '((t :inherit error))
  "Face for mentions of the current user.")

(defface neoment-emoticon '((t :inherit link))
  "Face for custom emoticons.")

(defface neoment-bubble-content
  '((((class color) (min-colors 88) (background dark))
     :background "gray25")
    (((class color) (min-colors 88) (background light))
     :background "gray85")
    (t :inherit highlight))
  "Face for the inside of bubbles.")

(defface neoment-bubble-border '((t))
  "Face for the edges of bubbles.
Its foreground is the background of `neoment-bubble-content'.")

(defface neoment-bubble-active-content '((t :inherit isearch))
  "Face for the inside of active bubbles.")

(defface neoment-bubble-active-border '((t))
  "Face for the edges of active bubbles.
Its foreground is the background of `neoment-bubble-active-content'.")

(defface neoment-room-icon '((t :inherit font-lock-comment-face))
  "Face for room icons.")

(defface neoment-room-icon-buffer '((t :inherit font-lock-keyword-face))
  "Face for icons of rooms open in a buffer.")

(defface neoment-room-icon-unread '((t :inherit font-lock-constant-face))
  "Face for icons of unread rooms.")

(defface neoment-room-time '((t :inherit font-lock-comment-face))
  "Face for relative times in the room list.")

(defface neoment-notification-dot '((t :inherit success))
  "Face for the unread dot.")

(defface neoment-notification-circle '((t :inherit warning))
  "Face for the notification badge.")

(defface neoment-notification-bell '((t :inherit error))
  "Face for the highlight badge.")

(defface neoment-room-call '((t :inherit success))
  "Face for the call icon of rooms with an active call.")

(defface neoment-room-space '((t :inherit font-lock-doc-face))
  "Face for space names in the room list.")

(defface neoment-last-message-tree '((t :inherit shadow))
  "Face for the tree line of last message previews.")

(defface neoment-last-message-sender '((t :inherit font-lock-variable-name-face))
  "Face for the sender of last message previews.")

(defface neoment-last-message '((t :inherit font-lock-comment-face))
  "Face for last message previews.")

(defface neoment-tombstone '((t :inherit warning))
  "Face for the notice of an upgraded room.")

(defface neoment-sync-ok '((t :inherit success))
  "Face for the synced indicator.")

(defface neoment-send-error '((t :inherit error))
  "Face for the line below a message that was not sent.")

(defface neoment-comment '((t :inherit font-lock-comment-face))
  "Face for secondary text such as state messages.")

(defface neoment-notice '((t :inherit shadow))
  "Face for the body of notice (`m.notice') messages, usually sent by bots.
It is layered under the faces of markdown styling, links and mentions.")

(defface neoment-undecryptable '((t :inherit (shadow italic)))
  "Face for the text shown in place of an encrypted message.")

(defface neoment-bold '((t :inherit bold))
  "Face for bold text in message bodies.")

(defface neoment-italic '((t :inherit italic))
  "Face for italic text in message bodies.")

(defface neoment-strike '((t :strike-through t))
  "Face for struck-through text in message bodies.")

(defface neoment-code '((t :inherit font-lock-constant-face))
  "Face for inline code and code blocks in message bodies.")

(defface neoment-heading '((t :inherit (bold font-lock-function-name-face)))
  "Face for heading lines in message bodies.")

(defface neoment-markup '((t :inherit shadow))
  "Face for markdown markers when they are shown.
See `neoment-room-hide-markup'.")

(defface neoment-link '((t :inherit link))
  "Face for link text in message bodies.")

(defface neoment-url-preview '((t :inherit shadow))
  "Face for the link preview blocks under messages.
See `neoment-url-previews'.")

(defface neoment-poll-selected '((t :inherit bold))
  "Face for the answers of a poll the user chose.")

(defface neoment-poll-winner '((t :inherit (bold success)))
  "Face for the winning answers of an ended poll.")

(defface neoment-poll-bar '((t :inherit shadow))
  "Face for the result bars of poll answers.")

(defface neoment-poll-status '((t :inherit neoment-comment))
  "Face for the status line under a poll.")

(defface neoment-search-match '((t :inherit match))
  "Face for the matches of a message search in its results.")

(defmacro neoment-faces--define-user-faces (parents)
  "Define the faces `neoment-user-1' ... inheriting from PARENTS."
  (let ((i 0) forms)
    (dolist (parent parents)
      (setq i (1+ i))
      (push `(defface ,(intern (format "neoment-user-%d" i))
               '((t :inherit (bold ,parent)))
               ,(format "Face number %d for sender names." i))
            forms))
    `(progn ,@(nreverse forms))))

(neoment-faces--define-user-faces
 (font-lock-function-name-face font-lock-type-face font-lock-variable-name-face
  font-lock-keyword-face font-lock-string-face font-lock-number-face
  font-lock-constant-face font-lock-comment-face font-lock-property-name-face
  font-lock-builtin-face font-lock-preprocessor-face font-lock-operator-face
  font-lock-warning-face font-lock-property-use-face font-lock-doc-face
  font-lock-negation-char-face font-lock-variable-use-face
  font-lock-function-call-face italic font-lock-regexp-grouping-backslash))

(defconst neoment-faces-user-count 20
  "Number of sender name faces.")

(defun neoment-faces-user-face (index)
  "Return the sender name face for INDEX (0-based, cycled)."
  (intern (format "neoment-user-%d" (1+ (mod index neoment-faces-user-count)))))

;;;; Bubble borders

(defvar neoment-faces--font-extents (make-hash-table :test 'eq)
  "Cache of font object -> (ASCENT . DESCENT) in pixels.")

(defun neoment-faces--background (face)
  "Return the background color of FACE, or nil when unspecified."
  (let ((bg (face-background face nil t)))
    (and bg (not (string-prefix-p "unspecified" bg)) bg)))

(defun neoment-faces--update (&rest _)
  "Recompute the bubble border faces from the current theme."
  (neoment-icon--clear-cache)
  (clrhash neoment-faces--font-extents)
  (let ((default-bg (neoment-faces--background 'default)))
    (pcase-dolist (`(,border . ,content)
                   '((neoment-bubble-border . neoment-bubble-content)
                     (neoment-bubble-active-border
                      . neoment-bubble-active-content)))
      (set-face-attribute border nil
                          :foreground (or (neoment-faces--background content)
                                          'unspecified)
                          :background (or default-bg 'unspecified)))))

(defun neoment-faces-setup ()
  "Compute the bubble faces and keep them in sync with the theme."
  (neoment-faces--update)
  (add-hook 'enable-theme-functions #'neoment-faces--update)
  (add-hook 'disable-theme-functions #'neoment-faces--update))

;;;; Bubble edges

(defconst neoment-faces-bubble-edges-nerd (cons "" "")
  "Rounded bubble edges (Nerd Font).")

(defconst neoment-faces-bubble-edges-fallback (cons "▐" "▌")
  "Bubble edges used when the Nerd Font glyphs cannot be displayed.")

(defvar neoment--bubble-edges neoment-faces-bubble-edges-nerd
  "The (LEFT . RIGHT) bubble edges used by the renderers.")

(defun neoment-faces--private-use-chars ()
  "Return the private-use characters of the icons and bubble edges."
  (let (chars)
    (dolist (str (append (mapcar #'cdr neoment-icons)
                         (mapcar #'cdr neoment-default-icons)
                         (list (car neoment-faces-bubble-edges-nerd)
                               (cdr neoment-faces-bubble-edges-nerd))))
      (mapc (lambda (c)
              (when (or (<= #xE000 c #xF8FF) (<= #xF0000 c #xFFFFD))
                (cl-pushnew c chars)))
            str))
    (nreverse chars)))

(defun neoment-faces-setup-icon-font ()
  "Route Neoment's private-use icon characters to `neoment-icon-font-family'.
The font is appended to the default fontset, so fonts you already set for
those characters win.  It does nothing in terminal frames, when the option
is nil, when the family is not installed, or when already applied."
  (let ((family neoment-icon-font-family))
    (when (and family
               (display-graphic-p)
               (fboundp 'set-fontset-font)
               (not (equal family neoment-icon--font-applied))
               (find-font (font-spec :family family)))
      (dolist (char (neoment-faces--private-use-chars))
        (set-fontset-font t char (font-spec :family family) nil 'append))
      (setq neoment-icon--font-applied family)
      (neoment-icon--clear-cache))))

(defun neoment-faces-bubble-edges (&optional frame)
  "Return the (LEFT . RIGHT) bubble edges to use in FRAME."
  (neoment-faces-setup-icon-font)
  (let ((frame (or frame (selected-frame))))
    (if (and (display-graphic-p frame)
             (not (char-displayable-p #xE0B6)))
        neoment-faces-bubble-edges-fallback
      neoment-faces-bubble-edges-nerd)))

;;;; Cap images

(defvar neoment-faces--cap-images (make-hash-table :test 'equal)
  "Memoised cap image specs, keyed by the arguments that built them.")

(defun neoment-faces--cap-svg (side edges width height)
  "Return the SVG data of the SIDE cap for EDGES, WIDTH x HEIGHT pixels.
The shape is drawn in `currentColor' on a transparent background."
  (let ((shape
         (if (equal edges neoment-faces-bubble-edges-fallback)
             (format "<rect x=\"%s\" y=\"0\" width=\"%s\" height=\"%d\" fill=\"currentColor\"/>"
                     (if (eq side 'left) (/ width 2.0) 0)
                     (/ width 2.0) height)
           (format "<path d=\"%s\" fill=\"currentColor\"/>"
                   (if (eq side 'left)
                       (format "M %d 0 A %d %s 0 0 0 %d %d Z"
                               width width (/ height 2.0) width height)
                     (format "M 0 0 A %d %s 0 0 1 0 %d Z"
                             width (/ height 2.0) height))))))
    (format "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 %d %d\">%s</svg>"
            width height width height shape)))

(defun neoment-faces--image-ascent (height pct)
  "Return the pixels above the baseline of an image HEIGHT px tall.
PCT is its `:ascent' percentage.  This is the computation of
`image_ascent' in image.c, float rounding included."
  (truncate (* height (/ pct 100.0))))

(defun neoment-faces--ascent-pct (ascent height)
  "Return the smallest `:ascent' percentage for ASCENT px of HEIGHT.
That is the smallest percentage, at most 100, whose image ascent is at
least ASCENT pixels."
  (let ((pct (ceiling (* 100 ascent) height)))
    ;; Float error can land one pixel short, e.g. height 50, ascent 29.
    (while (and (< pct 100)
                (< (neoment-faces--image-ascent height pct) ascent))
      (setq pct (1+ pct)))
    pct))

(defun neoment-faces--cap-image (side edges width ascent descent)
  "Return the image spec of a bubble cap.
SIDE is `left' or `right'.  EDGES is `neoment-faces-bubble-edges-nerd'
\(a rounded cap) or `neoment-faces-bubble-edges-fallback' (a half
block).  The image is WIDTH pixels wide and ASCENT + DESCENT pixels
tall, with ASCENT pixels above the baseline.  When no integer `:ascent'
percentage gives exactly ASCENT pixels, as for 29 or 58 of 100, the
image is one pixel taller, with one pixel more above the baseline.
Specs are memoised."
  (let ((key (list side edges width ascent descent)))
    (or (gethash key neoment-faces--cap-images)
        (let* ((height (+ ascent descent))
               (pct (neoment-faces--ascent-pct ascent height)))
          (when (and (<= height 100)
                     (/= (neoment-faces--image-ascent height pct) ascent))
            (setq height (1+ height)
                  pct (neoment-faces--ascent-pct (1+ ascent) height)))
          (puthash key
                   (list 'image :type 'svg
                         :data (neoment-faces--cap-svg side edges width height)
                         :width width :height height
                         :scale 1 :ascent pct)
                   neoment-faces--cap-images)))))

;;;; Row metrics

(defun neoment-faces--font-extents (font)
  "Return (ASCENT . DESCENT) of the font object FONT, or nil."
  (when font
    (or (gethash font neoment-faces--font-extents)
        (let* ((info (ignore-errors (query-font font)))
               (extents (and info
                             (numberp (aref info 4)) (numberp (aref info 5))
                             (cons (aref info 4) (aref info 5)))))
          (when extents
            (puthash font extents neoment-faces--font-extents))))))

(defun neoment-faces--emoji-p (chars)
  "Return non-nil when CHARS hold U+FE0F or an `emoji'-script character."
  (or (memq #xFE0F chars)
      (cl-some (lambda (c) (eq (aref char-script-table c) 'emoji)) chars)))

(defun neoment-faces-row-metrics (string &optional window face)
  "Return the (ASCENT . DESCENT) in pixels of a line showing STRING.
The extents are the largest of the default font of WINDOW, the fonts
that draw the characters of STRING in FACE (the bubble edge characters
and characters under a `display' property excluded), the emoji font in
FACE when STRING holds an emoji, and a custom reaction image one
`window-default-font-height' tall, centred on the line.  FACE defaults
to `neoment-bubble-content'.  WINDOW defaults to the selected window.
Fonts are looked up with WINDOW's buffer current, or the current buffer
when WINDOW is nil, and on strings that carry a face, so the buffer's
face remapping, such as `text-scale-mode', counts.  Return nil when the
frame is not graphic or its default font cannot be measured."
  (let* ((buffer (if (window-live-p window) (window-buffer window) (current-buffer)))
         (window (or window (selected-window)))
         (frame (and (window-live-p window) (window-frame window)))
         (face (or face 'neoment-bubble-content)))
    (with-current-buffer buffer
      (when-let* (((and frame (display-graphic-p frame)))
                  (default (neoment-faces--font-extents
                            (ignore-errors
                              (font-at 0 window (propertize " " 'face 'default))))))
        (let* ((edge-chars (mapcar #'string-to-char
                                   (list (car neoment-faces-bubble-edges-nerd)
                                         (cdr neoment-faces-bubble-edges-nerd)
                                         (car neoment-faces-bubble-edges-fallback)
                                         (cdr neoment-faces-bubble-edges-fallback))))
               (faced (let ((s (copy-sequence string)))
                        (add-face-text-property 0 (length s) face t s)
                        s))
               (all (list default))
               seen)
          (dotimes (i (length faced))
            (let ((c (aref faced i)))
              (unless (or (memq c seen) (memq c edge-chars)
                          (get-text-property i 'display faced))
                (push c seen)
                (let ((extents (neoment-faces--font-extents
                                (ignore-errors (font-at i window faced)))))
                  (when extents (push extents all))))))
          (when (neoment-faces--emoji-p seen)
            (let ((extents (neoment-faces--font-extents
                            (ignore-errors
                              (font-at 0 window (propertize "\U0001F600" 'face face))))))
              (when extents (push extents all))))
          ;; Custom reaction images are this tall and centred on the line.
          (let ((height (ignore-errors (window-default-font-height window))))
            (when (and (integerp height) (> height 0))
              (let ((ascent (ceiling (+ height (car default) (- (cdr default))) 2)))
                (push (cons ascent (- height ascent)) all))))
          (cons (apply #'max (mapcar #'car all))
                (apply #'max (mapcar #'cdr all))))))))

(defun neoment-faces-bubble (content &optional active metrics window)
  "Return CONTENT wrapped in bubble edges.
With ACTIVE, use the active bubble faces.  METRICS, when non-nil, is
the (ASCENT . DESCENT) of the line, as `neoment-faces-row-metrics'
returns it: in a graphic frame that can show SVG images the edge
characters are then drawn as cap images that span the whole line,
one column of WINDOW wide.  WINDOW is the window the line was
measured in; when nil, the selected frame and the current buffer's
default font width are used.  The text and faces are the same either
way."
  (let* ((border (if active 'neoment-bubble-active-border 'neoment-bubble-border))
         (inner (if active 'neoment-bubble-active-content 'neoment-bubble-content))
         (left (propertize (car neoment--bubble-edges) 'face border))
         (right (propertize (cdr neoment--bubble-edges) 'face border)))
    (when (and metrics (> (+ (car metrics) (cdr metrics)) 0)
               (if (window-live-p window)
                   (display-graphic-p (window-frame window))
                 (display-graphic-p))
               (image-type-available-p 'svg))
      (let ((width (max 1 (or (ignore-errors
                                (if (window-live-p window)
                                    (window-font-width window)
                                  (default-font-width)))
                              (frame-char-width)))))
        (setq left (propertize left 'display
                               (neoment-faces--cap-image
                                'left neoment--bubble-edges width
                                (car metrics) (cdr metrics)))
              right (propertize right 'display
                                (neoment-faces--cap-image
                                 'right neoment--bubble-edges width
                                 (car metrics) (cdr metrics))))))
    (concat left (propertize content 'face inner) right)))

(defun neoment-faces-measure-window ()
  "Return the window a bubble of the current buffer is measured in, or nil.
This is the first window showing the buffer, in any frame."
  (car (get-buffer-window-list (current-buffer) nil t)))

(defun neoment-faces-measured-bubble (content &optional active extra)
  "Return CONTENT wrapped in bubble edges, as `neoment-faces-bubble' does.
With ACTIVE, use the active bubble faces.  CONTENT, followed by EXTRA
when non-nil, is measured with `neoment-faces-row-metrics' in
`neoment-faces-measure-window' and the bubble's content face, so in a
graphic frame that can show SVG images the caps span the line's full
height.  EXTRA is other text drawn on the same glyph row, such as the
margin anchor of a message's first line; it is not part of the result.
The text and faces are the same either way."
  (let* ((window (neoment-faces-measure-window))
         (metrics (neoment-faces-row-metrics
                   (if extra (concat content extra) content) window
                   (if active 'neoment-bubble-active-content 'neoment-bubble-content))))
    (neoment-faces-bubble content active metrics window)))

(defun neoment-faces-buffer-bubble-edges ()
  "Return the bubble edges for the frame showing the current buffer."
  (let ((window (neoment-faces-measure-window)))
    (neoment-faces-bubble-edges (and window (window-frame window)))))

(provide 'neoment-faces)
;;; neoment-faces.el ends here
