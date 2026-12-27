;;; neoment-media-test.el --- Tests for media  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 8 of the port: downloads, inline images, opening and saving
;; attachments, uploads, clipboard images and popups.

;;; Code:

(require 'test-helper)
(require 'neoment-media)
(require 'neoment-compose)
(require 'neoment-emoji)

(defvar neoment-media-test--http nil
  "HTTP handler of the media tests.")

(defmacro neoment-media-test (&rest body)
  "Run BODY with a client, room `room' (!r:s) and a fake HTTP layer.
Downloads write \"data\" to the requested output file."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-media--downloads (make-hash-table :test 'equal))
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
             (neoment-icons neoment-default-icons)
             (neoment-media-test--http
              (lambda (args)
                (if (eq (plist-get args :as) 'file)
                    (progn (with-temp-file (plist-get args :output-file) (insert "data"))
                           (list :ok (plist-get args :output-file)))
                  '(:ok ((content_uri . "mxc://s/up")))))))
         (neoment-test-new-client)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-name room) "dev"
                 (neoment-room-encryption room) 'unencrypted)
           (neoment-room-set-tracked room t)
           (neoment-test-with-http (lambda (args) (funcall neoment-media-test--http args))
             ,@body))))))

(defun neoment-media-test-buffer (message)
  "Return a rendered room buffer showing MESSAGE, with point on it."
  (puthash (neoment-message-id message) message
           (neoment-room-messages (neoment-get-room "!r:s")))
  (let ((buffer (generate-new-buffer "neoment-media-test")))
    (neoment-room--setup-buffer buffer "!r:s")
    (switch-to-buffer buffer)
    (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
      (neoment-room-render-buffer))
    (goto-char (point-min))
    (forward-line 1)
    buffer))

(defmacro neoment-media-test-gui (&rest body)
  "Run BODY as in a GUI frame, with `create-image' returning a fake image."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
             ((symbol-function 'display-images-p) (lambda (&rest _) t))
             ;; Their GUI code paths need a real font, absent in batch.
             ((symbol-function 'window-default-font-height) (lambda (&rest _) 16))
             ((symbol-function 'window-font-width) (lambda (&rest _) 8))
             ((symbol-function 'image-size) (lambda (&rest _) '(16 . 16)))
             ((symbol-function 'create-image)
              (lambda (file _type _data &rest props) (append (list 'image :file file) props))))
     ,@body))

(defun neoment-media-test-image-message (id &rest props)
  "Return an image message ID (cat.png); PROPS override the defaults."
  (apply #'neoment-message--create
         (append props
                 (list :id id :sender "@a:s" :content "cat.png" :timestamp 1000
                       :attachment (list :type 'image :filename "cat.png"
                                         :mimetype "image/png"
                                         :mxc-url (concat "mxc://s/" (substring id 1)))))))

(defun neoment-media-test-height (key)
  "Return the max height of KEY's displayed inline image."
  (plist-get (cdr (get-text-property (neoment-room--image-position key) 'display))
             :max-height))

(defun neoment-media-test-expected-height (fraction)
  "Return the max height of an image without a known size at FRACTION."
  (cdr (neoment-media-image-size (get-buffer-window (current-buffer)) nil nil fraction)))

(defun neoment-media-test-hashed-p (path stem ext)
  "Return non-nil when the file name of PATH is STEM, a hash and EXT."
  (string-match-p (concat "\\`" (regexp-quote stem) "-[0-9a-f]\\{32\\}"
                          (regexp-quote ext) "\\'")
                  (file-name-nondirectory path)))

(defun neoment-media-test-on-image-p (key)
  "Return non-nil when point is on the image line of KEY."
  (equal (get-text-property (line-beginning-position) 'neoment-image) key))

;;;; Showing a resized image

(defmacro neoment-media-test-clipped (clipped &rest body)
  "Run BODY with `pos-visible-in-window-p' reporting CLIPPED.
When the form CLIPPED is non-nil, positions are partly visible (clipped
at the bottom); otherwise they are fully visible."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'pos-visible-in-window-p)
              (lambda (&rest _) (if ,clipped '(0 300 0 120 400 9) '(0 300)))))
     ,@body))

(defun neoment-media-test-header-start (key)
  "Return the start of the header line of KEY's inline image."
  (save-excursion
    (goto-char (neoment-room--image-position key))
    (forward-line -1)
    (point)))

(defun neoment-media-test-earlier-messages ()
  "Add a few text messages before the test image message."
  (dotimes (i 4)
    (let ((id (format "$e%d" i)))
      (puthash id (neoment-message--create :id id :sender "@b:s"
                                           :content (format "earlier %d" i)
                                           :timestamp (+ 100 i))
               (neoment-room-messages (neoment-get-room "!r:s"))))))

;;;; 8.1 Download

(ert-deftest neoment-media-download-cache-and-guard ()
  (neoment-media-test
    (let (a b)
      (neoment-media-image-file "mxc://s/img" (lambda (r) (setq a r)))
      (neoment-media-image-file "mxc://s/img" (lambda (r) (setq b r)))
      (should (= (length neoment-test--requests) 1))
      (let ((req (car neoment-test--requests)))
        (should (equal (plist-get req :url)
                       "https://hs.example/_matrix/client/v1/media/download/s/img"))
        (should (equal (cdr (assoc "Authorization" (plist-get req :headers))) "Bearer TOKEN")))
      (should (equal a b))
      (should (file-exists-p (plist-get a :ok)))
      (should (string-prefix-p (neoment-storage-media-dir) (plist-get a :ok)))
      ;; Inline image cache names are the same as before the hashed names.
      (should (equal (file-name-nondirectory (plist-get a :ok))
                     (concat "image-" (substring (secure-hash 'sha256 "mxc://s/img") 0 32)))))
    (let (r)
      (neoment-media-download "https://evil.example/x.png" "x.png" (lambda (x) (setq r x)))
      (should (plist-get r :error))
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-media-file-name ()
  (let ((hash (lambda (mxc) (substring (secure-hash 'sha256 mxc) 0 32)))
        (fits (lambda (name)
                (< (string-bytes (encode-coding-string (concat name ".part") 'utf-8))
                   255))))
    (should (equal (neoment-media--file-name "mxc://s/doc" "report.pdf")
                   (concat "report-" (funcall hash "mxc://s/doc") ".pdf")))
    (should (equal (neoment-media--file-name "mxc://s/x" "notes")
                   (concat "notes-" (funcall hash "mxc://s/x"))))
    (should-not (equal (neoment-media--file-name "mxc://s/a1" "General.png")
                       (neoment-media--file-name "mxc://s/a2" "General.png")))
    (should (equal (neoment-media--file-name "mxc://s/img" "image")
                   (concat "image-" (funcall hash "mxc://s/img"))))
    ;; Long names are cut so the name and ".part" fit in 255 bytes.
    (dolist (encryption (list nil neoment-test-encryption))
      (dolist (char '(?a ?漢))
        (let ((name (neoment-media--file-name
                     "mxc://s/l" (concat (make-string 300 char) ".abcdefghijklmno") encryption)))
          (should (funcall fits (concat name ".plain")))
          (should (string-suffix-p ".abcdefghijklmno" name)))))
    (let ((name (neoment-media--file-name "mxc://s/l" (concat (make-string 300 ?a) ".png"))))
      (should (funcall fits name))
      (should (string-suffix-p ".png" name)))
    ;; Multibyte stems keep the most whole characters that fit in 150
    ;; bytes: 75 two-byte or 50 three-byte characters.
    (dolist (case '((?é . 75) (?漢 . 50)))
      (let ((name (neoment-media--file-name
                   "mxc://s/m" (concat (make-string 200 (car case)) ".jpg"))))
        (should (funcall fits name))
        (should (equal name (concat (make-string (cdr case) (car case)) "-"
                                    (funcall hash "mxc://s/m") ".jpg")))))
    ;; Very long names are capped quickly.
    (let* ((start (float-time))
           (name (neoment-media--file-name
                  "mxc://s/h" (concat (make-string 60000 ?a) ".png"))))
      (should (< (- (float-time) start) 1.0))
      (should (equal name (concat (make-string 150 ?a) "-"
                                  (funcall hash "mxc://s/h") ".png"))))
    ;; Unusual extensions stay in the stem.
    (let ((long-ext (concat "x." (make-string 20 ?b))))
      (should (equal (neoment-media--file-name "mxc://s/e" long-ext)
                     (concat long-ext "-" (funcall hash "mxc://s/e")))))
    (should (equal (neoment-media--file-name "mxc://s/e" "x.a b")
                   (concat "x.a_b-" (funcall hash "mxc://s/e"))))
    (should (string-prefix-p "media-" (neoment-media--file-name "mxc://s/e" "")))))

(ert-deftest neoment-media-download-same-name ()
  (neoment-media-test
    (let (a1 a2 again)
      (neoment-media-download "mxc://s/a1" "General.png" (lambda (r) (setq a1 r)))
      (neoment-media-download "mxc://s/a2" "General.png" (lambda (r) (setq a2 r)))
      (should (= (length neoment-test--requests) 2))
      (should-not (equal (plist-get a1 :ok) (plist-get a2 :ok)))
      (should (neoment-media-test-hashed-p (plist-get a1 :ok) "General" ".png"))
      (should (neoment-media-test-hashed-p (plist-get a2 :ok) "General" ".png"))
      (neoment-media-download "mxc://s/a1" "General.png" (lambda (r) (setq again r)))
      (should (= (length neoment-test--requests) 2))
      (should (equal again a1)))))

;;;; Private media files

(ert-deftest neoment-media-download-private-mode ()
  (skip-unless (not (memq system-type '(windows-nt ms-dos))))
  (neoment-media-test
    ;; The HTTP layer writes the file with mode 0644.
    (let ((neoment-media-test--http
           (lambda (args)
             (let ((out (plist-get args :output-file)))
               (with-temp-file out (insert "data"))
               (set-file-modes out #o644)
               (list :ok out))))
          r)
      (neoment-media-download "mxc://s/doc" "doc.pdf" (lambda (x) (setq r x)))
      (should (file-exists-p (plist-get r :ok)))
      (should (= (logand #o777 (file-modes (plist-get r :ok))) #o600))
      (should (= (logand #o777 (file-modes (neoment-storage-media-dir))) #o700)))
    ;; A file left by an older version is reused and tightened.
    (let ((path (expand-file-name (neoment-media--file-name "mxc://s/old" "old.pdf")
                                  (neoment-storage-media-dir)))
          (calls (length neoment-test--requests))
          r)
      (write-region "old" nil path nil 'silent)
      (set-file-modes path #o644)
      (neoment-media-download "mxc://s/old" "old.pdf" (lambda (x) (setq r x)))
      (should (equal (plist-get r :ok) path))
      (should (= (length neoment-test--requests) calls))
      (should (= (logand #o777 (file-modes path)) #o600)))))

;;;; 8.2 Inline images

(ert-deftest neoment-media-terminal-shows-bubble-only ()
  (neoment-media-test
    (save-window-excursion
      (let ((buffer (neoment-media-test-buffer
                     (neoment-message--create :id "$i" :sender "@a:s" :content "cat.png"
                                              :timestamp 1000
                                              :attachment '(:type image :mimetype "image/png"
                                                                  :mxc-url "mxc://s/cat")))))
        (unwind-protect
            (progn
              (should (string-search "Image: cat.png" (buffer-string)))
              (should-not (text-property-not-all (point-min) (point-max) 'neoment-image nil))
              (should-not (seq-find (lambda (u) (string-search "/media/" u))
                                    (neoment-test-request-urls)))
              (neoment-room-toggle-image-zoom)
              (should (neoment-test-message-p "No image on this line")))
          (kill-buffer buffer))))))

;; A line is the window's default line height, so tests stub it.

(ert-deftest neoment-media-usable-height ()
  (save-window-excursion
    (let ((w (selected-window))
          (body 600)
          (scroll-margin 0)
          (maximum-scroll-margin 0.25))
      (cl-letf (((symbol-function 'window-body-height) (lambda (&rest _) body))
                ((symbol-function 'neoment-media--line-height) (lambda (&rest _) 20)))
        ;; Body minus three lines.
        (should (= (neoment-media--usable-height w) 540))
        ;; The effective scroll margin is reserved at the top and bottom.
        (setq scroll-margin 2)
        (should (= (neoment-media--scroll-margin w) 2))
        (should (= (neoment-media--usable-height w) 460))
        ;; A very small window gives one line.
        (setq scroll-margin 0 body 50)
        (should (= (neoment-media--usable-height w) 20))))))

(ert-deftest neoment-media-line-height-includes-line-spacing ()
  (save-window-excursion
    (neoment-media-test-gui
      (with-temp-buffer
        (switch-to-buffer (current-buffer))
        (should (= (neoment-media--line-height (selected-window)) 16))
        (setq-local line-spacing 4)
        (should (= (neoment-media--line-height (selected-window)) 20))))))

(ert-deftest neoment-media-scroll-margin ()
  ;; Mirrors `window_scroll_margin' of redisplay, for a 20-line body.
  (save-window-excursion
    (let ((w (selected-window))
          (scroll-margin 10)
          (maximum-scroll-margin 0.25))
      (cl-letf (((symbol-function 'window-body-height) (lambda (&rest _) 400))
                ((symbol-function 'neoment-media--line-height) (lambda (&rest _) 20)))
        ;; Limited by `maximum-scroll-margin' times the body lines.
        (should (= (neoment-media--scroll-margin w) 5))
        (setq scroll-margin 3)
        (should (= (neoment-media--scroll-margin w) 3))
        ;; A `maximum-scroll-margin' that is not a float means 0.25.
        (setq maximum-scroll-margin nil)
        (should (= (neoment-media--scroll-margin w) 3))
        (setq scroll-margin 10)
        (should (= (neoment-media--scroll-margin w) 5))
        (setq maximum-scroll-margin 1)
        (should (= (neoment-media--scroll-margin w) 5))
        ;; The ratio is clamped to 0.0-0.5, and the margin to (lines - 1) / 2.
        (setq maximum-scroll-margin 0.9 scroll-margin 50)
        (should (= (neoment-media--scroll-margin w) 9))
        (setq maximum-scroll-margin -1.0)
        (should (= (neoment-media--scroll-margin w) 0))
        ;; A `scroll-margin' that is not positive gives 0.
        (setq maximum-scroll-margin 0.25)
        (dolist (margin '(0 -3))
          (setq scroll-margin margin)
          (should (= (neoment-media--scroll-margin w) 0)))))))

(ert-deftest neoment-media-image-size ()
  (save-window-excursion
    (let ((w (selected-window))
          (scroll-margin 0))
      (cl-letf (((symbol-function 'window-width) (lambda (&rest _) 100))
                ((symbol-function 'window-body-height) (lambda (&rest _) 1060))
                ((symbol-function 'frame-char-height) (lambda (&rest _) 20))
                ((symbol-function 'frame-char-width) (lambda (&rest _) 10)))
        (should (equal (neoment-media-image-size w nil nil 0.2) '(960 . 200)))
        (should (equal (neoment-media-image-size w 300 100 0.2) '(300 . 100)))
        ;; Dimensions that are not numbers of at least 1 are ignored.
        (should (equal (neoment-media-image-size w "300" "100" 0.2) '(960 . 200)))
        (should (equal (neoment-media-image-size w 0 -5 0.2) '(960 . 200)))
        (should (equal (neoment-media-image-size w :false :false 0.2) '(960 . 200)))
        (should (equal (neoment-media-image-size w 0.5 0.5 0.2) '(960 . 200)))
        (should (equal (neoment-media-image-size w nil 5000 1.0) '(960 . 1000)))
        (should (equal (neoment-media-image-size w 300 700 1.0) '(300 . 700)))
        ;; A zoomed image is shorter than the window body.
        (should (< (cdr (neoment-media-image-size w nil 5000 1.0)) 1060))))))

(ert-deftest neoment-media-avatar-size ()
  (save-window-excursion
    (let ((w (selected-window))
          (body-height 600))
      (cl-letf (((symbol-function 'window-body-width) (lambda (&rest _) 800))
                ((symbol-function 'window-body-height) (lambda (&rest _) body-height))
                ((symbol-function 'frame-char-width) (lambda (&rest _) 10))
                ((symbol-function 'frame-char-height) (lambda (&rest _) 20)))
        ;; Zoomed: body width, body height minus three lines.
        (should (equal (neoment-media-avatar-size w t) '(800 . 540)))
        ;; A body of at most three lines gives one line.
        (setq body-height 60)
        (should (equal (neoment-media-avatar-size w t) '(800 . 20)))
        (setq body-height 10)
        (should (equal (neoment-media-avatar-size w t) '(800 . 20)))
        ;; Not zoomed, or no window: 16x8 characters.
        (should (equal (neoment-media-avatar-size w nil) '(160 . 160)))
        (should (equal (neoment-media-avatar-size nil t) '(160 . 160)))
        (should (equal (neoment-media-avatar-size nil nil) '(160 . 160)))))))

(ert-deftest neoment-media-avatar-size-uses-window-frame ()
  ;; The 16x8 size comes from the frame of WINDOW, not the selected frame.
  (let ((w (selected-window))
        (frame-of-w 'gui-frame)
        frames)
    (cl-letf (((symbol-function 'window-frame) (lambda (&rest _) frame-of-w))
              ((symbol-function 'selected-frame) (lambda () 'tty-frame))
              ((symbol-function 'frame-char-width)
               (lambda (&optional f) (push f frames) (if (eq f 'gui-frame) 10 1)))
              ((symbol-function 'frame-char-height)
               (lambda (&optional f) (push f frames) (if (eq f 'gui-frame) 20 1))))
      (should (equal (neoment-media-avatar-size w nil) '(160 . 160)))
      (should (equal (delete-dups frames) '(gui-frame)))
      ;; Without a window, the selected frame is used.
      (setq frames nil)
      (should (equal (neoment-media-avatar-size nil nil) '(16 . 8)))
      (should (equal (delete-dups frames) '(tty-frame))))))

(ert-deftest neoment-media-video-thumbnail-without-size ()
  ;; A video whose thumbnail has no thumbnail_info is shown at the window limits.
  (neoment-media-test
    (let* ((attachment (neoment-events--attachment
                        '((msgtype . "m.video") (url . "mxc://s/v")
                          (info . ((thumbnail_url . "mxc://s/t"))))
                        'video))
           (message (neoment-message--create :id "$v" :sender "@a:s" :content "v.mp4"
                                             :timestamp 1000 :attachment attachment))
           (thumb (neoment-media--image-attachment message)))
      (should (equal (plist-get thumb :mxc-url) "mxc://s/t"))
      (save-window-excursion
        (cl-letf (((symbol-function 'window-width) (lambda (&rest _) 100))
                  ((symbol-function 'window-body-height) (lambda (&rest _) 1060))
                  ((symbol-function 'frame-char-height) (lambda (&rest _) 20))
                  ((symbol-function 'frame-char-width) (lambda (&rest _) 10))
                  (scroll-margin 0))
          (should (equal (neoment-media-image-size
                          (selected-window) (plist-get thumb :width)
                          (plist-get thumb :height) 0.2)
                         '(960 . 200))))))))

(ert-deftest neoment-media-image-fraction ()
  (with-temp-buffer
    (should (= (neoment-media--image-fraction "$a") 0.2))
    (should (= (neoment-media--set-image-fraction "$a" 5) 1.0))
    (should (= (neoment-media--image-fraction "$a") 1.0))
    (should (= (neoment-media--set-image-fraction "$a" 0.01) 0.05))
    (should (= (neoment-media--image-fraction "$b") 0.2))
    ;; nil, or the default, removes the entry.
    (should (= (neoment-media--set-image-fraction "$a" nil) 0.2))
    (should-not neoment-room--image-heights)
    (neoment-media--set-image-fraction "$a" 0.5)
    (neoment-media--set-image-fraction "$a" (/ (* 0.2 1.25) 1.25))
    (should-not neoment-room--image-heights)))

;;;; Focusable image line

(ert-deftest neoment-media-image-window-prefers-graphic ()
  (cl-letf (((symbol-function 'get-buffer-window-list) (lambda (&rest _) '(tty-win gui-win)))
            ((symbol-function 'window-frame) (lambda (w) (if (eq w 'gui-win) 'gui 'tty)))
            ((symbol-function 'display-graphic-p) (lambda (frame) (eq frame 'gui)))
            ((symbol-function 'get-buffer-window) (lambda (&rest _) 'tty-win)))
    (should (eq (neoment-media--image-window (current-buffer)) 'gui-win))
    (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
      (should (eq (neoment-media--image-window (current-buffer)) 'tty-win)))))

(ert-deftest neoment-media-image-line ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (puthash "$t" (neoment-message--create :id "$t" :sender "@a:s" :content "hello"
                                               :timestamp 2000)
                 (neoment-room-messages (neoment-get-room "!r:s")))
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i"))))
          (unwind-protect
              (progn
                ;; Point is on the header; the image line is right below it.
                (should (get-text-property (point) 'neoment-header))
                (forward-line 1)
                (should (neoment-media-test-on-image-p "$i"))
                ;; The image is the first character of its line.
                (should (= (neoment-room--image-position "$i") (point)))
                (let ((img (neoment-room--image-position "$i")))
                  (should (equal (get-text-property img 'neoment-image-file)
                                 (plist-get (cdr (get-text-property img 'display)) :file))))
                (should (equal (neoment-message-id (neoment-room-message-at-point)) "$i"))
                (should (eq (key-binding "+") #'neoment-room-image-enlarge))
                (should (eq (key-binding "o") #'neoment-room-image-open))
                (should (eq (key-binding "r") #'neoment-room-reply))
                (end-of-line)
                (should (eq (key-binding "+") #'neoment-room-image-enlarge))
                ;; Copying leaves the image line out.
                (let ((copied (filter-buffer-substring (point-min) (point-max))))
                  (should (string-search "hello" copied))
                  (neoment-media--remove-images)
                  (should-not (neoment-room--image-position "$i"))
                  (should (equal copied (filter-buffer-substring (point-min) (point-max))))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-async-order ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((requests nil)
              (room (neoment-get-room "!r:s")))
          (setq neoment-media-test--http
                (lambda (args)
                  (if (eq (plist-get args :as) 'file)
                      (progn (push args requests) 'pending)
                    '(:ok nil))))
          (puthash "$a" (neoment-media-test-image-message "$a") (neoment-room-messages room))
          (let ((buffer (neoment-media-test-buffer
                         (neoment-media-test-image-message "$b" :timestamp 2000))))
            (unwind-protect
                ;; Replies in reverse order, then in order after a fresh render.
                (dolist (reverse '(t nil))
                  (unless reverse
                    (setq requests nil)
                    (dolist (file (directory-files (neoment-storage-media-dir) t "\\`image-"))
                      (delete-file file))
                    (neoment-room-render-buffer))
                  (should (= (length requests) 2))
                  (should-not (neoment-room--image-position "$a"))
                  ;; `requests' is newest first: $b, then $a.
                  (dolist (req (if reverse requests (reverse requests)))
                    (with-temp-file (plist-get req :output-file) (insert "data"))
                    (funcall (plist-get req :callback) (list :ok (plist-get req :output-file))))
                  (dolist (key '("$a" "$b"))
                    (goto-char (neoment-room--image-position key))
                    (forward-line -1)
                    (should (get-text-property (point) 'neoment-header))
                    (should (equal (get-text-property (point) 'neoment-message) key))))
              (kill-buffer buffer))))))))

;;;; Stable point with images

(ert-deftest neoment-media-anchor-body-line ()
  (neoment-media-test
    (save-window-excursion
      (let ((buffer (neoment-media-test-gui
                      (neoment-media-test-buffer
                       (neoment-media-test-image-message
                        "$i" :content "look at this\nsecond line")))))
        (unwind-protect
            (progn
              (should (neoment-room--image-position "$i"))
              (search-forward "second l")
              ;; The image disappears (terminal frame).
              (neoment-room-render-buffer)
              (should-not (neoment-room--image-position "$i"))
              (should (looking-at "ine"))
              ;; The image comes back.
              (neoment-media-test-gui (neoment-room-render-buffer))
              (should (neoment-room--image-position "$i"))
              (should (looking-at "ine"))
              ;; Point at the end of the header stays on the header.
              (goto-char (point-min))
              (forward-line 1)
              (end-of-line)
              (should (get-text-property (point) 'neoment-image))
              (neoment-room-render-buffer)
              (should (eolp))
              (should (get-text-property (line-beginning-position) 'neoment-header)))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-anchor-non-message-line ()
  (neoment-media-test
    (save-window-excursion
      (puthash "$t" (neoment-message--create :id "$t" :sender "@a:s" :content "hello"
                                             :timestamp (+ 1000 (* 2 86400000)))
               (neoment-room-messages (neoment-get-room "!r:s")))
      (let ((buffer (neoment-media-test-gui
                      (neoment-media-test-buffer (neoment-media-test-image-message "$i")))))
        (unwind-protect
            (progn
              (should (neoment-room--image-position "$i"))
              ;; Point on the date separator of the later message, below the image.
              (goto-char (neoment-room--image-position "$i"))
              (while (or (get-text-property (point) 'neoment-message)
                         (looking-at-p "^\\s-*$"))
                (forward-line 1))
              (let ((line (buffer-substring (line-beginning-position) (line-end-position))))
                ;; The image disappears (terminal frame), then comes back.
                (neoment-room-render-buffer)
                (should-not (neoment-room--image-position "$i"))
                (should (equal line (buffer-substring (line-beginning-position)
                                                      (line-end-position))))
                (neoment-media-test-gui (neoment-room-render-buffer))
                (should (neoment-room--image-position "$i"))
                (should (equal line (buffer-substring (line-beginning-position)
                                                      (line-end-position))))))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-anchor-image-line ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i"))))
          (unwind-protect
              (progn
                (forward-line 1)
                (should (neoment-media-test-on-image-p "$i"))
                (let ((anchor (neoment-room--position-anchor (point))))
                  (should (equal (car anchor) "$i"))
                  (should (nth 2 anchor)))
                ;; A new message arrives and the image is cached.
                (puthash "$n" (neoment-message--create :id "$n" :sender "@b:s"
                                                       :content "new" :timestamp 3000)
                         (neoment-room-messages (neoment-get-room "!r:s")))
                (neoment-room-render-buffer)
                (should (string-search "new" (buffer-string)))
                (should (= (point) (neoment-room--image-position "$i")))
                ;; A window start on the image line stays at the line start.
                (let ((w (get-buffer-window buffer)))
                  (set-window-start w (line-beginning-position))
                  (neoment-room-render-buffer)
                  (should (= (window-start w) (line-beginning-position)))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-toggle-quote-keeps-point ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer
                       (neoment-media-test-image-message
                        "$i" :content "caption"
                        :replying-to (neoment-message--create
                                      :id "$q" :sender "@b:s"
                                      :content "one\ntwo\nthree\nfour\nfive")))))
          (unwind-protect
              (progn
                ;; The image line is the reply's own bubble, after the quote.
                (goto-char (neoment-room--image-position "$i"))
                (should (neoment-media-test-on-image-p "$i"))
                (save-excursion
                  (forward-line -1)
                  (should (string-search "Image: cat.png" (thing-at-point 'line t)))
                  (forward-line -1)
                  (should (string-search "┃ three…" (thing-at-point 'line t))))
                (dolist (last-line '("┃ five" "┃ three…"))
                  (neoment-room-toggle-reply-quote)
                  (should (string-search last-line (buffer-string)))
                  (should (= (point) (neoment-room--image-position "$i"))))
                (dolist (text '("two" "caption"))
                  (goto-char (point-min))
                  (search-forward text)
                  (goto-char (match-beginning 0))
                  (dotimes (_ 2)
                    (neoment-room-toggle-reply-quote)
                    (should (looking-at-p text)))))
            (kill-buffer buffer)))))))

;;;; Image keymap: zoom and resize

(ert-deftest neoment-media-image-resize-in-place ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i"))))
          (unwind-protect
              (progn
                (forward-line 1)
                (set-buffer-modified-p nil)
                (let ((pos (point))
                      (text (buffer-substring-no-properties (point-min) (point-max))))
                  (neoment-room-image-enlarge)
                  (should (= (point) pos))
                  (should-not (buffer-modified-p))
                  (should (equal text (buffer-substring-no-properties (point-min) (point-max))))
                  (should (= (neoment-media-test-height "$i")
                             (neoment-media-test-expected-height 0.25)))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-zoom ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i"))))
          (unwind-protect
              (progn
                ;; Zoom in on the image.
                (forward-line 1)
                (let ((pos (point)))
                  (should (eq (key-binding "z") #'neoment-room-toggle-image-zoom))
                  (neoment-room-toggle-image-zoom)
                  (should (= (point) pos))
                  (should (= (neoment-media--image-fraction "$i") 1.0))
                  (should (= (neoment-media-test-height "$i")
                             (neoment-media-test-expected-height 1.0)))
                  (neoment-room-toggle-image-zoom)
                  (should (= (neoment-media--image-fraction "$i") 0.2))
                  (should (= (neoment-media-test-height "$i")
                             (neoment-media-test-expected-height 0.2))))
                ;; Zoom from the header line.
                (forward-line -1)
                (neoment-room-toggle-image-zoom)
                (should (= (neoment-media--image-fraction "$i") 1.0))
                (neoment-room-toggle-image-zoom)
                ;; A clipped image scrolls its header line to the window start,
                ;; in both directions, and point stays.
                (let ((w (selected-window))
                      (pos (point))
                      (scroll-margin 0))
                  (dolist (fraction '(1.0 0.2))
                    (set-window-start w (point-max))
                    (neoment-media-test-clipped t (neoment-room-toggle-image-zoom))
                    (should (= (neoment-media--image-fraction "$i") fraction))
                    (should (= (window-start w) (neoment-media-test-header-start "$i")))
                    (should (= (point) pos))))
                ;; Reset after `+'.
                (forward-line 1)
                (neoment-room-image-enlarge)
                (neoment-room-toggle-image-zoom)
                (should (= (neoment-media--image-fraction "$i") 0.2))
                (should-not neoment-room--image-heights)
                ;; No image elsewhere.
                (goto-char (point-min))
                (neoment-room-toggle-image-zoom)
                (should (neoment-test-message-p "No image on this line")))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-enlarge-shrink ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i"))))
          (unwind-protect
              (progn
                (forward-line 1)
                (neoment-room-image-enlarge)
                (should (< (abs (- (neoment-media--image-fraction "$i") 0.25)) 1e-9))
                ;; The size survives a render.
                (neoment-room-render-buffer)
                (should (neoment-media-test-on-image-p "$i"))
                (should (= (neoment-media-test-height "$i")
                           (neoment-media-test-expected-height 0.25)))
                (neoment-room-image-shrink)
                (should (= (neoment-media--image-fraction "$i") 0.2))
                ;; Limits.
                (neoment-media--set-image-fraction "$i" 0.05)
                (neoment-room-image-shrink)
                (should (= (neoment-media--image-fraction "$i") 0.05))
                (should (neoment-test-message-p "Image is at its minimum size"))
                (neoment-media--set-image-fraction "$i" 1.0)
                (let ((w (selected-window))
                      (scroll-margin 0))
                  ;; No scroll when the size cannot change.
                  (set-window-start w (point-max))
                  (neoment-media-test-clipped t (neoment-room-image-enlarge))
                  (should (= (neoment-media--image-fraction "$i") 1.0))
                  (should (neoment-test-message-p "Image is at its maximum size"))
                  (should (= (window-start w) (point-max)))
                  ;; `+' on a clipped image scrolls to its header line; point stays.
                  (neoment-media--set-image-fraction "$i" 0.2)
                  (let ((pos (point)))
                    (neoment-media-test-clipped t (neoment-room-image-enlarge))
                    (should (< (abs (- (neoment-media--image-fraction "$i") 0.25)) 1e-9))
                    (should (= (window-start w) (neoment-media-test-header-start "$i")))
                    (should (= (point) pos)))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-keys-outside-image ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer
                       (neoment-media-test-image-message "$i" :content "caption"))))
          (unwind-protect
              (progn
                ;; The header line, then the caption line right after the image.
                (should-not (eq (key-binding "+") #'neoment-room-image-enlarge))
                (forward-line 2)
                (should (looking-at-p "caption"))
                (should-not (eq (key-binding "+") #'neoment-room-image-enlarge))
                (should (eq (key-binding "o") #'neoment-room-open-attachment))
                (neoment-room-image-enlarge)
                (should (neoment-test-message-p "No image on this line"))
                (should-not neoment-room--image-heights))
            (kill-buffer buffer)))))))

;;;; Show the whole image after a resize

(ert-deftest neoment-media-show-image ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-earlier-messages)
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i")))
              (scroll-margin 0))
          (unwind-protect
              (let* ((w (selected-window))
                     (header (neoment-media-test-header-start "$i"))
                     (image-line (save-excursion
                                   (goto-char (neoment-room--image-position "$i"))
                                   (line-beginning-position))))
                (should (> (count-lines (point-min) header) 2))
                ;; Clipped image, point on the header line.
                (goto-char header)
                (set-window-start w (point-min))
                (neoment-media-test-clipped t (neoment-media--show-image "$i"))
                (should (= (window-start w) header))
                (should (= (point) header))
                ;; Clipped image, point on the image line.
                (goto-char image-line)
                (set-window-start w (point-min))
                (neoment-media-test-clipped t (neoment-media--show-image "$i"))
                (should (= (window-start w) header))
                (should (= (point) image-line))
                ;; A fully visible image does not scroll.
                (set-window-start w (point-min))
                (neoment-media-test-clipped nil (neoment-media--show-image "$i"))
                (should (= (window-start w) (point-min)))
                ;; The scroll margin is kept above the header line, in screen
                ;; lines of the window's line height.
                (let ((scroll-margin 2))
                  (cl-letf (((symbol-function 'neoment-media--line-height)
                             (lambda (&rest _) 1)))
                    (neoment-media-test-clipped t (neoment-media--show-image "$i")))
                  (should (= (window-start w)
                             (save-excursion (goto-char header) (vertical-motion -2 w) (point))))
                  (should (= (point) image-line)))
                ;; Not before the start of the buffer.
                (let ((scroll-margin 50)
                      (maximum-scroll-margin 0.5))
                  (cl-letf (((symbol-function 'window-body-height) (lambda (&rest _) 200)))
                    (neoment-media-test-clipped t (neoment-media--show-image "$i")))
                  (should (= (window-start w) (point-min)))))
            (kill-buffer buffer)))))))

;; In batch every screen line is one "pixel" tall, so the line height is 1.

(defmacro neoment-media-test-start-above (&rest body)
  "Run BODY in a buffer of 30 lines, a previous line, a header and an image.
The previous line is bound to `prev', the header start to `header' and
the image line end to `image-end'.  Text with the `test-tall' property
measures 40 pixels more, like an image."
  (declare (indent 0))
  `(save-window-excursion
     (with-temp-buffer
       (switch-to-buffer (current-buffer))
       (visual-line-mode 1)
       (dotimes (i 30) (insert (format "line %d\n" i)))
       (let* ((orig (symbol-function 'window-text-pixel-size))
              (prev (point))
              header image-end)
         (cl-letf (((symbol-function 'neoment-media--line-height) (lambda (&rest _) 1))
                   ((symbol-function 'window-text-pixel-size)
                    (lambda (window from to)
                      (let ((size (funcall orig window from to)))
                        (cons (car size)
                              (+ (cdr size)
                                 (if (text-property-any from (min (1+ to) (point-max))
                                                        'test-tall t)
                                     40 0)))))))
           ,@body)))))

(defun neoment-media-test-insert-image (prev-text)
  "Insert PREV-TEXT, a header and an image line; return (HEADER . IMAGE-END)."
  (insert prev-text "\n")
  (let ((header (point)))
    (insert "header\nimage\n")
    (dotimes (i 30) (insert (format "after %d\n" i)))
    (cons header (+ header (length "header\nimage")))))

(ert-deftest neoment-media-start-above-wrapped-line ()
  ;; A previous line wrapped over 4 screen lines counts by its screen lines.
  (neoment-media-test-start-above
    (pcase-let ((`(,header . ,image-end)
                 (neoment-media-test-insert-image (make-string 300 ?x)))
                (w (selected-window))
                (scroll-margin 2)
                (maximum-scroll-margin 0.25))
      (let ((start (neoment-media--start-above w header image-end)))
        (should (= (cdr start) 0))
        ;; Inside the wrapped line, two screen lines above the header.
        (should (< prev (car start) header))
        (should (= (car start) (save-excursion (goto-char header)
                                               (vertical-motion -2 w) (point))))
        (should (= (cdr (window-text-pixel-size w (car start) (1- header))) 2))))))

(ert-deftest neoment-media-start-above-tall-line ()
  ;; A previous line taller than the room left is partly hidden by vscroll.
  (neoment-media-test-start-above
    (pcase-let ((`(,header . ,image-end)
                 (neoment-media-test-insert-image (propertize "tall" 'test-tall t)))
                (w (selected-window))
                (scroll-margin 2)
                (maximum-scroll-margin 0.25))
      (should (> (+ 41 2 2 2) (window-body-height w t)))
      (let ((start (neoment-media--start-above w header image-end)))
        ;; The tall line starts the window; all but the margin is hidden.
        (should (= (car start) prev))
        (should (= (cdr start) (- 41 2)))))))

(ert-deftest neoment-media-start-above-short-lines ()
  (neoment-media-test-start-above
    (pcase-let ((`(,header . ,image-end) (neoment-media-test-insert-image "short"))
                (w (selected-window))
                (maximum-scroll-margin 0.25))
      ;; Two short lines above the header.
      (let ((scroll-margin 2))
        (should (equal (neoment-media--start-above w header image-end)
                       (cons (save-excursion (goto-char header) (forward-line -2) (point))
                             0))))
      ;; No margin: the header starts the window.
      (let ((scroll-margin 0))
        (should (equal (neoment-media--start-above w header image-end) (cons header 0))))
      ;; Not before the start of the buffer.
      (let ((scroll-margin 2))
        (should (equal (neoment-media--start-above w (point-min) image-end)
                       (cons (point-min) 0)))))))

(ert-deftest neoment-media-show-image-after-render ()
  ;; A render after a zoom keeps the header line at the window start.
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-earlier-messages)
        (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i")))
              (scroll-margin 0))
          (unwind-protect
              (let ((w (selected-window)))
                (goto-char (neoment-media-test-header-start "$i"))
                (set-window-start w (point-min))
                (neoment-media-test-clipped t (neoment-room-toggle-image-zoom))
                (should (= (window-start w) (neoment-media-test-header-start "$i")))
                (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
                  (neoment-room-render-buffer))
                (should (neoment-room--image-position "$i"))
                (should (= (window-start w) (neoment-media-test-header-start "$i"))))
            (kill-buffer buffer)))))))

;;;; Open image in image-mode

(ert-deftest neoment-media-image-open ()
  (neoment-media-test
    (save-window-excursion
      (cl-letf (((symbol-function 'image-mode) (lambda () (setq major-mode 'image-mode))))
        (let ((buffer (neoment-media-test-gui
                        (neoment-media-test-buffer (neoment-media-test-image-message "$i")))))
          (unwind-protect
              (progn
                (forward-line 1)
                (neoment-room-image-open)
                (let ((image (get-buffer "*neoment-image: cat.png*")))
                  (should image)
                  (should (eq (buffer-local-value 'major-mode image) 'image-mode))
                  (should (equal (with-current-buffer image (buffer-string)) "data"))
                  (should (equal (buffer-local-value 'default-directory image)
                                 (file-name-as-directory (neoment-storage-media-dir))))
                  ;; The full attachment shares the cache name of `o'.
                  (should (file-exists-p (expand-file-name
                                          (neoment-media--file-name "mxc://s/i" "cat.png")
                                          (neoment-storage-media-dir))))
                  (switch-to-buffer buffer)
                  (neoment-room-image-open)
                  (should (eq (get-buffer "*neoment-image: cat.png*") image))
                  (should (= 1 (seq-count (lambda (b) (equal (buffer-name b)
                                                             "*neoment-image: cat.png*"))
                                          (buffer-list))))))
            (when (get-buffer "*neoment-image: cat.png*")
              (kill-buffer "*neoment-image: cat.png*"))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-open-video-and-error ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (neoment-on-open-attachment-function (lambda (path att) (push (list path att) got))))
        (let ((buffer (neoment-media-test-gui
                        (neoment-media-test-buffer
                         (neoment-message--create
                          :id "$v" :sender "@a:s" :content "clip.mp4" :timestamp 1000
                          :attachment '(:type video :filename "clip.mp4" :mxc-url "mxc://s/v"
                                              :thumbnail (:type image :mxc-url "mxc://s/vt")))))))
          (forward-line 1)
          (should (neoment-media-test-on-image-p "$v"))
          (neoment-room-image-open)
          (should (neoment-media-test-hashed-p (car (car got)) "clip" ".mp4"))
          (should (eq (plist-get (cadr (car got)) :type) 'video))
          (kill-buffer buffer))
        (let ((buffer (neoment-media-test-gui
                        (neoment-media-test-buffer (neoment-media-test-image-message "$e")))))
          (forward-line 1)
          (setq neoment-media-test--http (lambda (_) '(:error (:error "boom"))))
          (neoment-room-image-open)
          (should (neoment-test-message-p "Error fetching attachment: boom"))
          (should-not (get-buffer "*neoment-image: cat.png*"))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-image-open-same-filename ()
  (neoment-media-test
    (save-window-excursion
      (cl-letf (((symbol-function 'image-mode) (lambda () (setq major-mode 'image-mode))))
        (setq neoment-media-test--http
              (lambda (args)
                (if (eq (plist-get args :as) 'file)
                    (progn (with-temp-file (plist-get args :output-file)
                             (insert (plist-get args :url)))
                           (list :ok (plist-get args :output-file)))
                  '(:ok nil))))
        (puthash "$a" (neoment-media-test-image-message "$a")
                 (neoment-room-messages (neoment-get-room "!r:s")))
        (let ((buffer (neoment-media-test-gui
                        (neoment-media-test-buffer
                         (neoment-media-test-image-message "$b" :timestamp 2000))))
              (opened nil))
          (unwind-protect
              (cl-flet ((open (key)
                          (switch-to-buffer buffer)
                          (goto-char (neoment-room--image-position key))
                          (neoment-room-image-open)
                          (push (current-buffer) opened)
                          (current-buffer)))
                (let ((a (open "$a"))
                      (b (open "$b")))
                  (should-not (eq a b))
                  (should (string-match-p "/a\\'" (with-current-buffer a (buffer-string))))
                  (should (string-match-p "/b\\'" (with-current-buffer b (buffer-string))))
                  (should (string-prefix-p "*neoment-image: cat.png*" (buffer-name b)))
                  (should (eq (open "$a") a))))
            (mapc (lambda (b) (when (buffer-live-p b) (kill-buffer b))) opened)
            (kill-buffer buffer)))))))

;; The quote of an image shows its bubble, never the image itself.
(ert-deftest neoment-media-image-reply-quote-has-no-image ()
  (neoment-media-test
    (save-window-excursion
      (let* ((image (neoment-media-test-image-message "$i"))
             (reply (neoment-message--create :id "$r" :sender "@b:s" :content "ok"
                                             :timestamp 2000 :replying-to image)))
        (puthash "$i" image (neoment-room-messages (neoment-get-room "!r:s")))
        (let ((buffer (neoment-media-test-gui (neoment-media-test-buffer reply))))
          (unwind-protect
              (progn
                (should (neoment-room--image-position "$i"))
                (should-not (neoment-room--image-position "$r"))
                (goto-char (point-min))
                (should (re-search-forward "^┃ .*Image: cat\\.png" nil t)))
            (kill-buffer buffer)))))))

(defun neoment-media-test-message-lines (key)
  "Return the lines of message KEY in the current buffer, in order.
Each is (TEXT . KIND): KIND is `image' for the inline image line,
`quote' for a line with reply quote text, and nil otherwise."
  (let (lines)
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (let ((bol (line-beginning-position))
              (eol (line-end-position)))
          (when (equal (get-text-property bol 'neoment-message) key)
            (push (cons (buffer-substring-no-properties bol eol)
                        (cond ((get-text-property bol 'neoment-image) 'image)
                              ((text-property-any bol eol 'neoment-reply-quote t) 'quote)))
                  lines)))
        (forward-line 1)))
    (nreverse lines)))

(defun neoment-media-test-line-index (lines regexp)
  "Return the index of the first of LINES whose text matches REGEXP."
  (cl-position-if (lambda (line) (string-match-p regexp (car line))) lines))

(defun neoment-media-test-image-reply (&optional caption)
  "Return a rendered buffer with @b:s's image shot.png replying to \"hi\".
CAPTION is the caption of the image, if any.  The reply is $r."
  (let ((text (neoment-message--create :id "$t" :sender "@a:s" :content "hi"
                                       :timestamp 1000)))
    (puthash "$t" text (neoment-room-messages (neoment-get-room "!r:s")))
    (neoment-media-test-buffer
     (neoment-message--create
      :id "$r" :sender "@b:s" :content (or caption "shot.png") :timestamp 2000
      :replying-to text
      :attachment (list :type 'image :filename "shot.png" :mimetype "image/png"
                        :mxc-url "mxc://s/r")))))

;; The image of a reply comes after the whole quote, right after its bubble.
(ert-deftest neoment-media-image-reply-after-quote ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-image-reply)))
          (unwind-protect
              (let* ((lines (neoment-media-test-message-lines "$r"))
                     (image (cl-position 'image lines :key #'cdr)))
                (should image)
                (should (string-match-p "┃ @a:s:\\'" (car (nth 0 lines))))
                (should (string-match-p "\\`┃ hi\\'" (car (nth 1 lines))))
                (should (string-match-p "\\`[^┃]*Image: shot\\.png" (car (nth 2 lines))))
                (should-not (cdr (nth 2 lines)))
                (should (= image 3))
                (should-not (memq 'quote (mapcar #'cdr (nthcdr image lines)))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-reply-caption-after-image ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-image-reply "look")))
          (unwind-protect
              (let* ((lines (neoment-media-test-message-lines "$r"))
                     (bubble (neoment-media-test-line-index lines "Image: shot\\.png"))
                     (image (cl-position 'image lines :key #'cdr))
                     (caption (neoment-media-test-line-index lines "\\`look\\'")))
                (should (and bubble image caption))
                (should (= image (1+ bubble)))
                (should (= caption (1+ image)))
                (should-not (memq 'quote (mapcar #'cdr (nthcdr image lines)))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-image-reply-to-image ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let* ((a (neoment-message--create
                   :id "$a" :sender "@a:s" :content "a.png" :timestamp 1000
                   :attachment (list :type 'image :filename "a.png" :mimetype "image/png"
                                     :mxc-url "mxc://s/a")))
               (b (neoment-message--create
                   :id "$b" :sender "@b:s" :content "b.png" :timestamp 2000
                   :replying-to a
                   :attachment (list :type 'image :filename "b.png" :mimetype "image/png"
                                     :mxc-url "mxc://s/b"))))
          (puthash "$a" a (neoment-room-messages (neoment-get-room "!r:s")))
          (let ((buffer (neoment-media-test-buffer b)))
            (unwind-protect
                (let* ((lines (neoment-media-test-message-lines "$b"))
                       (quoted (neoment-media-test-line-index lines "\\`┃ .*Image: a\\.png"))
                       (bubble (neoment-media-test-line-index lines "\\`[^┃]*Image: b\\.png"))
                       (image (cl-position 'image lines :key #'cdr)))
                  (should (neoment-room--image-position "$a"))
                  (should (and quoted bubble image))
                  (should (eq (cdr (nth quoted lines)) 'quote))
                  (should (< quoted bubble))
                  (should (= image (1+ bubble)))
                  (should (= 1 (cl-count 'image lines :key #'cdr))))
              (kill-buffer buffer))))))))

;; `z' works from the bubble line of a reply, and still from its header.
(ert-deftest neoment-media-image-reply-zoom-from-bubble ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-image-reply)))
          (unwind-protect
              (progn
                (goto-char (point-min))
                (re-search-forward "^[^┃\n]*Image: shot\\.png")
                (neoment-room-toggle-image-zoom)
                (should (= (neoment-media--image-fraction "$r") 1.0))
                (neoment-room-toggle-image-zoom)
                (should (= (neoment-media--image-fraction "$r")
                           neoment-media-image-default-height))
                (goto-char (point-min))
                (re-search-forward "┃ @a:s:$")
                (should (get-text-property (line-beginning-position) 'neoment-header))
                (neoment-room-toggle-image-zoom)
                (should (= (neoment-media--image-fraction "$r") 1.0))
                (neoment-room-toggle-image-zoom)
                (should (= (neoment-media--image-fraction "$r")
                           neoment-media-image-default-height)))
            (kill-buffer buffer)))))))

;; Zooming a reply's image keeps its header line on screen when it fits,
;; and never scrolls point out of view.
(ert-deftest neoment-media-image-reply-start ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-image-reply))
              (scroll-margin 0))
          (unwind-protect
              (let* ((w (selected-window))
                     (line (lambda (regexp)
                             (save-excursion
                               (goto-char (point-min))
                               (re-search-forward regexp)
                               (line-beginning-position))))
                     (header (funcall line "┃ @a:s:$"))
                     (quoted (funcall line "^┃ hi$"))
                     (bubble (funcall line "^[^┃\n]*Image: shot\\.png"))
                     (image-line (save-excursion
                                   (goto-char (neoment-room--image-position "$r"))
                                   (line-beginning-position))))
                (should (< header quoted bubble image-line))
                (should (= (neoment-media--message-header-start bubble "$r") header))
                ;; Header through image fits: the header line comes first.
                (dolist (pt (list header quoted bubble image-line))
                  (should (equal (neoment-media--image-start w "$r" pt) (cons header 0))))
                ;; It does not fit: the bubble line, or point's line above it.
                (cl-letf (((symbol-function 'window-body-height) (lambda (&rest _) 2)))
                  (should (equal (neoment-media--image-start w "$r" header) (cons header 0)))
                  (should (equal (neoment-media--image-start w "$r" (1+ quoted))
                                 (cons quoted 0)))
                  (should (equal (neoment-media--image-start w "$r" bubble) (cons bubble 0)))
                  (should (equal (neoment-media--image-start w "$r" image-line)
                                 (cons bubble 0))))
                ;; `z' on the header line of a clipped image: point stays visible.
                (dolist (body '(nil 2))
                  (goto-char header)
                  (set-window-start w (point-min))
                  (cl-letf (((symbol-function 'window-body-height)
                             (if body (lambda (&rest _) body)
                               (symbol-function 'window-body-height))))
                    (neoment-media-test-clipped t (neoment-room-toggle-image-zoom)))
                  (should (= (window-start w) header))
                  (should (= (point) header))
                  (neoment-media--set-image-fraction "$r" nil)))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-window-start-on-missing-image ()
  (neoment-media-test
    (save-window-excursion
      (let ((buffer (neoment-media-test-gui
                      (neoment-media-test-buffer (neoment-media-test-image-message "$i")))))
        (unwind-protect
            (progn
              (forward-line 1)
              (should (neoment-media-test-on-image-p "$i"))
              (set-window-start (selected-window) (point) t)
              ;; The image disappears (terminal frame).
              (neoment-room-render-buffer)
              (should-not (neoment-room--image-position "$i"))
              (let ((start (window-start)))
                (should (= start (save-excursion (goto-char start) (line-beginning-position))))
                (should (get-text-property start 'neoment-header))))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-image-stale-callbacks ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (let ((requests nil)
              (markers nil)
              (orig (symbol-function 'neoment-media--place-image)))
          (setq neoment-media-test--http
                (lambda (args)
                  (if (eq (plist-get args :as) 'file)
                      (progn (push args requests) 'pending)
                    '(:ok nil))))
          (cl-letf (((symbol-function 'neoment-media--place-image)
                     (lambda (buf tick marker file key)
                       (push marker markers)
                       (funcall orig buf tick marker file key))))
            (let ((buffer (neoment-media-test-buffer (neoment-media-test-image-message "$i")))
                  (deliver (lambda ()
                             (let ((req (car requests)))
                               (with-temp-file (plist-get req :output-file) (insert "data"))
                               (funcall (plist-get req :callback)
                                        (list :ok (plist-get req :output-file)))))))
              (unwind-protect
                  (progn
                    ;; A re-render while the download is in flight.
                    (should (= (length requests) 1))
                    (neoment-room-render-buffer)
                    (should (= (length requests) 1))
                    (funcall deliver)
                    (should (= (length markers) 2))
                    (should-not (seq-some #'marker-buffer markers))
                    ;; Only the current render placed an image, below its header.
                    (goto-char (point-min))
                    (let ((lines 0))
                      (while (not (eobp))
                        (when (get-text-property (line-beginning-position) 'neoment-image)
                          (cl-incf lines))
                        (forward-line 1))
                      (should (= lines 1)))
                    (goto-char (neoment-room--image-position "$i"))
                    (forward-line -1)
                    (should (get-text-property (point) 'neoment-header))
                    ;; The buffer is killed before the download ends.
                    (setq requests nil markers nil)
                    (dolist (file (directory-files (neoment-storage-media-dir) t "\\`image-"))
                      (delete-file file))
                    (neoment-room-render-buffer)
                    (should (= (length requests) 1))
                    (kill-buffer buffer)
                    (funcall deliver)
                    (should (= (length markers) 1))
                    (should-not (marker-buffer (car markers))))
                (when (buffer-live-p buffer) (kill-buffer buffer))))))))))

(ert-deftest neoment-media-image-error-keeps-view ()
  (neoment-media-test
    (save-window-excursion
      (let ((buffer (neoment-media-test-gui
                      (neoment-media-test-buffer
                       (neoment-media-test-image-message "$i" :content "look at this")))))
        (unwind-protect
            (progn
              (search-forward "look")
              (neoment-media-test-gui
                (cl-letf (((symbol-function 'neoment-media--download-attachment)
                           (lambda (&rest _) (error "Disk full"))))
                  (neoment-room-render-buffer)))
              (should (looking-at " at this"))
              (should-not (neoment-room--image-position "$i")))
          (kill-buffer buffer))))))

;;;; 8.3 Open

(defmacro neoment-media-test-mailcap (&rest body)
  "Run BODY with a fixed mailcap table that only knows .mov and .pdf."
  (declare (indent 0))
  `(let ((mailcap-mime-extensions '((".mov" . "video/quicktime")
                                    (".pdf" . "application/pdf"))))
     (cl-letf (((symbol-function 'mailcap-parse-mimetypes) #'ignore))
       ,@body)))

(ert-deftest neoment-media-mimetype-extension ()
  (neoment-media-test-mailcap
    (should (equal (neoment-media--mimetype-extension "video/quicktime") ".mov"))
    (should (equal (neoment-media--mimetype-extension "video/mp4") ".mp4"))
    (should (equal (neoment-media--mimetype-extension "audio/mpeg") ".mp3"))
    (should (equal (neoment-media--mimetype-extension "video/mp4; codecs=avc1") ".mp4"))
    (should (equal (neoment-media--mimetype-extension "Video/MP4") ".mp4"))
    (should-not (neoment-media--mimetype-extension "application/x-unknown-thing"))
    (should-not (neoment-media--mimetype-extension nil))))

(ert-deftest neoment-media-attachment-file-name ()
  (neoment-media-test-mailcap
    (should (equal (neoment-media-attachment-file-name
                    '(:type file :filename "report.pdf") "see this")
                   "report.pdf"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/quicktime") "video-output-2.mov")
                   "video-output-2.mov"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4") "Look at this")
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type file :mimetype "application/x-unknown-thing") "hello")
                   "attachment"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4") "first line\nclip.mov")
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4") "dir/clip.mov")
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4") ".mov")
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type file :filename "") "a.txt")
                   "a.txt"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4") "Meet at 3.30")
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4") "...mov")
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type video :mimetype "video/mp4")
                    (concat (make-string 120 ?a) ".mov"))
                   "attachment.mp4"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type file :filename "../../.bashrc") "x")
                   ".bashrc"))
    (should (equal (neoment-media-attachment-file-name
                    '(:type file :filename "dir/" :mimetype "text/plain") "x")
                   "attachment.txt"))
    (dolist (name '(".." "a/.." "."))
      (should (equal (neoment-media-attachment-file-name
                      `(:type file :filename ,name :mimetype "text/plain") "x")
                     "attachment.txt")))
    (dolist (body '("a\\b.mov" "a\0b.mov" "C:clip.mov" "a.abcdefghijk"))
      (should (equal (neoment-media-attachment-file-name
                      '(:type video :mimetype "video/mp4") body)
                     "attachment.mp4")))))

(ert-deftest neoment-media-mimetype-extension-prefers-builtin ()
  (let ((mailcap-mime-extensions '((".m4a" . "audio/mpeg")
                                   (".mp3" . "audio/mpeg")
                                   ("" . "text/plain")
                                   (".qt" . "video/x-weird"))))
    (cl-letf (((symbol-function 'mailcap-parse-mimetypes) #'ignore))
      (should (equal (neoment-media--mimetype-extension "audio/mpeg") ".mp3"))
      (should (equal (neoment-media--mimetype-extension "text/plain") ".txt"))
      (should (equal (neoment-media--mimetype-extension "video/x-weird") ".qt")))
    (let ((mailcap-mime-extensions '(("" . "application/x-empty"))))
      (cl-letf (((symbol-function 'mailcap-parse-mimetypes) #'ignore))
        (should-not (neoment-media--mimetype-extension "application/x-empty"))))))

(ert-deftest neoment-media-image-mimetype ()
  (neoment-test-with-temp-dir
    (let ((dir user-emacs-directory))
      (dolist (case '((png . "image/png") (jpeg . "image/jpeg")
                      (gif . "image/gif") (webp . "image/webp")))
        (should (equal (neoment-media--image-mimetype
                        (neoment-test-write-image
                         (expand-file-name (symbol-name (car case)) dir) (car case)))
                       (cdr case))))
      (let ((gif87 (expand-file-name "old" dir)))
        (let ((coding-system-for-write 'binary))
          (write-region "GIF87a\x01\0" nil gif87 nil 'silent))
        (should (equal (neoment-media--image-mimetype gif87) "image/gif")))
      ;; The name does not count.
      (should (equal (neoment-media--image-mimetype
                      (neoment-test-write-image (expand-file-name "x.png" dir) 'jpeg))
                     "image/jpeg"))
      (let ((unknown (neoment-test-write-image (expand-file-name "random" dir) 'unknown)))
        (cl-letf (((symbol-function 'executable-find) #'ignore))
          (should-not (neoment-media--image-mimetype unknown)))
        ;; Only image types from the `file' tool are accepted.
        (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) "/usr/bin/file"))
                  ((symbol-function 'call-process)
                   (lambda (&rest _) (insert "image/avif\n") 0)))
          (should (equal (neoment-media--image-mimetype unknown) "image/avif")))
        (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) "/usr/bin/file"))
                  ((symbol-function 'call-process)
                   (lambda (&rest _) (insert "application/octet-stream\n") 0)))
          (should-not (neoment-media--image-mimetype unknown)))))))

(defmacro neoment-media-test-images (served &rest body)
  "Run BODY with `neoment-media-image-file' serving fixture images.
SERVED is an alist of (MXC . TYPE): each download writes the bytes of
TYPE to the cache file of MXC; an MXC not in it fails with \"boom\".
In BODY, `got' holds the (PATH ATTACHMENT) handler calls, newest first."
  (declare (indent 1))
  `(neoment-media-test
     (let* ((got nil)
            (served ,served)
            (neoment-on-open-attachment-function
             (lambda (path att) (push (list path att) got))))
       (ignore served)
       (cl-letf (((symbol-function 'neoment-media-image-file)
                  (lambda (mxc callback)
                    (let ((type (alist-get mxc served nil nil #'equal)))
                      (funcall
                       callback
                       (if type
                           (list :ok (neoment-test-write-image
                                      (expand-file-name
                                       (concat "image-" (md5 mxc))
                                       (neoment-storage-media-dir))
                                      type))
                         '(:error (:status 500 :error "boom"))))))))
         ,@body))))

(ert-deftest neoment-media-open-image ()
  (neoment-media-test-images '(("mxc://s/j" . jpeg) ("mxc://s/w" . webp)
                               ("mxc://s/g" . gif) ("mxc://s/u" . unknown)
                               ("mxc://s/p" . png))
    (cl-letf (((symbol-function 'executable-find) #'ignore))
      (neoment-media-open-image "mxc://s/j" "Dev Room" 'avatar)
      (let ((path (car (car got))) (att (cadr (car got))))
        (should (neoment-media-test-hashed-p path "Dev_Room" ".jpg"))
        (should (equal (file-name-directory path) (neoment-storage-media-dir)))
        (should (equal (plist-get att :mimetype) "image/jpeg"))
        (should (equal (plist-get att :filename) "Dev_Room.jpg"))
        (should (eq (plist-get att :type) 'image))
        (should (eq (plist-get att :origin) 'avatar))
        (should (equal (plist-get att :mxc-url) "mxc://s/j"))
        (should (equal (plist-get att :url) (neoment-events-mxc-to-url "mxc://s/j"))))
      (dolist (case '(("mxc://s/w" "pic.webp" "image/webp")
                      ("mxc://s/g" "pic.gif" "image/gif")
                      ("mxc://s/u" "pic.png" "image/png")))
        (neoment-media-open-image (car case) "pic" 'emoticon)
        (should (neoment-media-test-hashed-p
                 (car (car got)) "pic" (file-name-extension (nth 1 case) t)))
        (should (equal (plist-get (cadr (car got)) :filename) (nth 1 case)))
        (should (equal (plist-get (cadr (car got)) :mimetype) (nth 2 case))))
      ;; Images of different types under one name get separate copies.
      (neoment-media-open-image "mxc://s/p" "Dev" 'avatar)
      (let ((png (car (car got))))
        (should (neoment-media-test-hashed-p png "Dev" ".png"))
        (neoment-media-open-image "mxc://s/j" "Dev" 'avatar)
        (should (neoment-media-test-hashed-p (car (car got)) "Dev" ".jpg"))
        (should (file-exists-p png)))
      ;; Two images of the same type under the same name get separate copies.
      (neoment-media-open-image "mxc://s/w" "Dev" 'avatar)
      (let ((first (car (car got))))
        (should (neoment-media-test-hashed-p first "Dev" ".webp"))
        (setf (alist-get "mxc://s/w2" served nil nil #'equal) 'png)
        (neoment-media-open-image "mxc://s/w2" "Dev" 'avatar)
        (should (equal (plist-get (cadr (car got)) :filename) "Dev.png"))
        (setf (alist-get "mxc://s/w3" served nil nil #'equal) 'webp)
        (neoment-media-open-image "mxc://s/w3" "Dev" 'avatar)
        (should-not (equal (car (car got)) first))
        (should (equal (plist-get (cadr (car got)) :filename) "Dev.webp"))
        (should (equal (neoment-media--image-mimetype first) "image/webp"))
        ;; The copy of the first image is a copy of its own cache file.
        (should (equal (with-temp-buffer
                         (set-buffer-multibyte nil)
                         (insert-file-contents-literally first)
                         (buffer-string))
                       (with-temp-buffer
                         (set-buffer-multibyte nil)
                         (insert-file-contents-literally
                          (expand-file-name (concat "image-" (md5 "mxc://s/w"))
                                            (neoment-storage-media-dir)))
                         (buffer-string)))))
      ;; A very long name still fits the file name limit.
      (let ((calls (length got)))
        (neoment-media-open-image "mxc://s/p" (make-string 300 ?R) 'avatar)
        (should (= (length got) (1+ calls)))
        (should (< (string-bytes (encode-coding-string
                                  (concat (file-name-nondirectory (car (car got))) ".part")
                                  'utf-8))
                   255))
        (should (string-suffix-p ".png" (car (car got))))
        (should (file-exists-p (car (car got))))
        (should-not (neoment-test-message-p "Error fetching attachment: ")))
      ;; A failed download calls no handler.
      (let ((calls (length got)))
        (neoment-media-open-image "mxc://s/missing" "Dev" 'avatar)
        (should (= (length got) calls))
        (should (neoment-test-message-p "Error fetching attachment: boom")))
      ;; A failed copy calls no handler either.
      (let ((calls (length got)))
        (cl-letf (((symbol-function 'copy-file)
                   (lambda (&rest _) (error "Disk full"))))
          (neoment-media-open-image "mxc://s/j" "Dev" 'avatar))
        (should (= (length got) calls))
        (should (neoment-test-message-p "Error fetching attachment: Disk full"))))))

(ert-deftest neoment-media-open-image-private-mode ()
  (skip-unless (not (memq system-type '(windows-nt ms-dos))))
  (neoment-media-test-images '(("mxc://s/p" . png))
    (let* ((modes nil)
           (neoment-on-open-attachment-function
            (lambda (path att)
              (push (logand #o777 (file-modes path)) modes)
              (push (list path att) got))))
      (neoment-media-open-image "mxc://s/p" "Dev" 'avatar)
      (should (equal modes '(#o600)))
      ;; A copy that already exists with mode 0644 is tightened.
      (set-file-modes (car (car got)) #o644)
      (neoment-media-open-image "mxc://s/p" "Dev" 'avatar)
      (should (equal modes '(#o600 #o600))))))

(defmacro neoment-media-test-file-tool (output &rest body)
  "Run BODY with the `file' tool stubbed to print OUTPUT.
The stub checks that stderr is discarded and that it runs in an
existing directory."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'executable-find) (lambda (&rest _) "/usr/bin/file"))
             ((symbol-function 'call-process)
              (lambda (_program _infile destination &rest _)
                (should (equal destination '(t nil)))
                (should (file-directory-p default-directory))
                (insert ,output)
                0)))
     ,@body))

(ert-deftest neoment-media-image-mimetype-edge-cases ()
  (neoment-test-with-temp-dir
    (let ((dir user-emacs-directory))
      (cl-letf (((symbol-function 'executable-find) #'ignore))
        (let ((empty (expand-file-name "empty" dir)))
          (write-region "" nil empty nil 'silent)
          (should-not (neoment-media--image-mimetype empty)))
        (let ((riff (expand-file-name "riff" dir))
              (coding-system-for-write 'binary))
          (write-region "RIFF\x01\x02" nil riff nil 'silent)
          (should-not (neoment-media--image-mimetype riff)))
        (should-error (neoment-media--image-mimetype
                       (expand-file-name "missing" dir))))
      ;; Only the first line of the `file' output counts.
      (let ((unknown (neoment-test-write-image (expand-file-name "u" dir) 'unknown)))
        (neoment-media-test-file-tool "image/avif\nextra line\n"
          (should (equal (neoment-media--image-mimetype unknown) "image/avif")))
        (neoment-media-test-file-tool ""
          (should-not (neoment-media--image-mimetype unknown)))))))

(ert-deftest neoment-media-mimetype-uses-file-tool ()
  (cl-letf (((symbol-function 'mailcap-file-name-to-mime-type) #'ignore))
    (neoment-media-test-file-tool "text/x-foo\n"
      (should (equal (neoment-media-mimetype "/tmp/x") "text/x-foo")))
    (neoment-media-test-file-tool "garbage\n"
      (should (equal (neoment-media-mimetype "/tmp/x") "application/octet-stream")))
    (cl-letf (((symbol-function 'executable-find) #'ignore))
      (should (equal (neoment-media-mimetype "/tmp/x") "application/octet-stream")))))

(ert-deftest neoment-media-open-image-detected-types ()
  (neoment-media-test-images '(("mxc://s/u" . unknown) ("mxc://s/p" . png))
    ;; A type found by the `file' tool gets its own extension.
    (neoment-media-test-file-tool "image/avif\n"
      (neoment-media-open-image "mxc://s/u" "pic" 'emoticon))
    (should (neoment-media-test-hashed-p (car (car got)) "pic" ".avif"))
    (should (equal (plist-get (cadr (car got)) :filename) "pic.avif"))
    (should (equal (plist-get (cadr (car got)) :mimetype) "image/avif"))
    ;; An image type without a known extension falls back to a PNG pair.
    (neoment-media-test-file-tool "image/x-neoment-unmapped\n"
      (neoment-media-open-image "mxc://s/u" "pic" 'emoticon))
    (should (neoment-media-test-hashed-p (car (car got)) "pic" ".png"))
    (should (equal (plist-get (cadr (car got)) :filename) "pic.png"))
    (should (equal (plist-get (cadr (car got)) :mimetype) "image/png"))
    ;; A name that sanitizes to nothing, or no name, uses "image".
    (cl-letf (((symbol-function 'executable-find) #'ignore))
      (neoment-media-open-image "mxc://s/p" "" 'avatar)
      (should (neoment-media-test-hashed-p (car (car got)) "image" ".png"))
      (should (equal (plist-get (cadr (car got)) :filename) "image.png"))
      (neoment-media-open-image "mxc://s/p" nil 'avatar)
      (should (neoment-media-test-hashed-p (car (car got)) "image" ".png"))
      (should (equal (plist-get (cadr (car got)) :filename) "image.png")))))

(ert-deftest neoment-media-open-image-missing-cache ()
  (neoment-media-test
    (let* ((got nil)
           (neoment-on-open-attachment-function
            (lambda (path att) (push (list path att) got))))
      (cl-letf (((symbol-function 'executable-find) #'ignore))
        (neoment-media--open-image-file
         (expand-file-name "no-such-file" (neoment-storage-media-dir))
         "mxc://s/gone" "Dev" 'avatar))
      (should-not got)
      (should (cl-some (lambda (m)
                         (string-prefix-p "[Neoment] Error fetching attachment: " m))
                       neoment-test--messages)))))

(ert-deftest neoment-media-open-emoticon-and-reaction-type ()
  (neoment-media-test-images '(("mxc://s/party" . gif) ("mxc://s/a" . webp))
    (save-window-excursion
      (let ((buffer (neoment-media-test-buffer
                     (neoment-message--create :id "$e" :sender "@a:s"
                                              :content "x [img: party](mxc://s/party)"
                                              :timestamp 1000))))
        (search-forward "[img")
        (should (get-text-property (point) 'neoment-emoticon))
        (neoment-room-open-attachment)
        (should (neoment-media-test-hashed-p (car (car got)) "party" ".gif"))
        (should (equal (plist-get (cadr (car got)) :filename) "party.gif"))
        (should (equal (plist-get (cadr (car got)) :mimetype) "image/gif"))
        (should (eq (plist-get (cadr (car got)) :origin) 'emoticon))
        (kill-buffer buffer))
      (let ((buffer (neoment-media-test-buffer
                     (neoment-message--create
                      :id "$c" :sender "@a:s" :content "hi" :timestamp 1000
                      :reactions '(("mxc://s/a" ("$r" . "@b:s")))
                      :reaction-shortcodes '(("mxc://s/a" . ":blob:"))))))
        (goto-char (next-single-property-change (point-min) 'neoment-reaction-image))
        (should (get-text-property (point) 'neoment-reaction))
        (neoment-room-open-attachment)
        (should (neoment-media-test-hashed-p (car (car got)) "blob" ".webp"))
        (should (equal (plist-get (cadr (car got)) :filename) "blob.webp"))
        (should (equal (plist-get (cadr (car got)) :mimetype) "image/webp"))
        (should (eq (plist-get (cadr (car got)) :origin) 'reaction))
        (kill-buffer buffer)))))

(ert-deftest neoment-media-open-attachment-derived-name ()
  (neoment-media-test
    (neoment-media-test-mailcap
      (save-window-excursion
        (let* ((got nil)
               (neoment-on-open-attachment-function
                (lambda (path att) (push (list path att) got))))
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create
                          :id "$v" :sender "@a:s" :content "clip.mov" :timestamp 1000
                          :attachment '(:type video :mimetype "video/quicktime"
                                              :mxc-url "mxc://s/v")))))
            (neoment-room-open-attachment)
            (should (neoment-media-test-hashed-p (car (car got)) "clip" ".mov"))
            (kill-buffer buffer))
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create
                          :id "$w" :sender "@a:s" :content "Look at this" :timestamp 1000
                          :attachment '(:type video :mimetype "video/mp4"
                                              :mxc-url "mxc://s/w")))))
            (neoment-room-open-attachment)
            (should (neoment-media-test-hashed-p (car (car got)) "attachment" ".mp4"))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-open-attachment ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (neoment-on-open-attachment-function (lambda (path att) (push (list path att) got)))
             (buffer (neoment-media-test-buffer
                      (neoment-message--create :id "$f" :sender "@a:s" :content "doc.pdf"
                                               :timestamp 1000
                                               :attachment '(:type file :filename "doc.pdf"
                                                                   :mxc-url "mxc://s/doc")))))
        (unwind-protect
            (progn
              (neoment-room-open-attachment)
              (should (neoment-media-test-hashed-p (car (car got)) "doc" ".pdf"))
              (should (eq (plist-get (cadr (car got)) :origin) 'message))
              (should (neoment-test-message-p "Fetching attachment doc.pdf..."))
              (should (neoment-test-message-p "Opening attachment doc.pdf...")))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-open-attachment-after-edit ()
  (neoment-media-test
    (save-window-excursion
      (setq neoment-media-test--http
            (lambda (args)
              (if (eq (plist-get args :as) 'file)
                  (progn (with-temp-file (plist-get args :output-file)
                           (insert (plist-get args :url)))
                         (list :ok (plist-get args :output-file)))
                '(:ok nil))))
      (let* ((got nil)
             (neoment-on-open-attachment-function
              (lambda (path att) (push (list path att) got)))
             (messages (neoment-room-messages (neoment-get-room "!r:s")))
             (contents (lambda (file)
                         (with-temp-buffer (insert-file-contents file) (buffer-string)))))
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create
                        :id "$f" :sender "@a:s" :content "report.pdf" :timestamp 1000
                        :attachment '(:type file :filename "report.pdf"
                                            :mxc-url "mxc://s/old")))))
          (neoment-room-open-attachment)
          (kill-buffer buffer))
        (should (string-suffix-p "/s/old" (funcall contents (car (car got)))))
        ;; An edit keeps the original id and file name but replaces the media.
        (clrhash messages)
        (let* ((edited (neoment-message--create
                        :id "$f2" :sender "@a:s" :content "report.pdf" :timestamp 1000
                        :edit-data '(:id "$f" :timestamp 2000)
                        :attachment '(:type file :filename "report.pdf"
                                            :mxc-url "mxc://s/new")))
               (buffer (neoment-media-test-buffer edited)))
          ;; Messages are kept under their effective id.
          (remhash "$f2" messages)
          (puthash "$f" edited messages)
          (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
            (neoment-room-render-buffer))
          (goto-char (point-min))
          (forward-line 1)
          (neoment-room-open-attachment)
          (kill-buffer buffer))
        (should (= (length got) 2))
        (should (= 2 (seq-count (lambda (r) (eq (plist-get r :as) 'file))
                                neoment-test--requests)))
        (should (neoment-media-test-hashed-p (car (car got)) "report" ".pdf"))
        (should-not (equal (car (car got)) (car (cadr got))))
        (should (string-suffix-p "/s/new" (funcall contents (car (car got)))))))))

(ert-deftest neoment-media-open-special-cases ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (neoment-on-open-attachment-function (lambda (path att) (push (list path att) got))))
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create :id "$t" :sender "@a:s" :content "plain"
                                                :timestamp 1000))))
          (neoment-room-open-attachment)
          (should (neoment-test-message-p "No link or attachment on this message"))
          (kill-buffer buffer))
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create :id "$l" :sender "@a:s" :content "here"
                                                :timestamp 1000 :attachment '(:type location)))))
          (neoment-room-open-attachment)
          (should (neoment-test-message-p "No URL for this location attachment"))
          (kill-buffer buffer))
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create :id "$l2" :sender "@a:s" :content "here"
                                                :timestamp 1000
                                                :attachment '(:type location :url "https://maps.google.com/?q=1,2")))))
          (neoment-room-open-attachment)
          (should (equal (car (car got)) "https://maps.google.com/?q=1,2"))
          (kill-buffer buffer))
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create :id "$e" :sender "@a:s"
                                                :content "x [img: :party:](mxc://s/party)"
                                                :timestamp 1000))))
          (search-forward "[img")
          (neoment-room-open-attachment)
          (should (neoment-media-test-hashed-p (car (car got)) "_party_" ".png"))
          (should (equal (plist-get (cadr (car got)) :filename) "_party_.png"))
          (should (eq (plist-get (cadr (car got)) :origin) 'emoticon))
          (should (equal (plist-get (cadr (car got)) :mimetype) "image/png"))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-open-custom-reaction ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (neoment-on-open-attachment-function (lambda (path att) (push (list path att) got))))
        (dolist (case '((((":party:" . "mxc://s/a")) . "party.png")
                        (nil . "mxc___s_a.png")))
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create
                          :id "$c" :sender "@a:s" :content "hi" :timestamp 1000
                          :reactions '(("mxc://s/a" ("$r" . "@b:s")))
                          :reaction-shortcodes (mapcar (lambda (p) (cons (cdr p) (car p)))
                                                       (car case))))))
            (goto-char (next-single-property-change (point-min) 'neoment-reaction-image))
            (neoment-room-open-attachment)
            (should (neoment-media-test-hashed-p
                     (car (car got)) (file-name-sans-extension (cdr case)) ".png"))
            (should (equal (plist-get (cadr (car got)) :filename) (cdr case)))
            (should (eq (plist-get (cadr (car got)) :origin) 'reaction))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-open-links ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (browsed nil)
             (neoment-on-open-attachment-function (lambda (path att) (push (list path att) got))))
        (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
          ;; Open a link
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create :id "$k" :sender "@a:s"
                                                  :content "see [docs](https://example.org)"
                                                  :timestamp 1000
                                                  :attachment '(:type file :filename "f.pdf"
                                                                      :mxc-url "mxc://s/f")))))
            (search-forward "[do")
            (neoment-room-open-attachment)
            (should (equal browsed '("https://example.org")))
            (should-not got)
            (should-not (neoment-test-message-p "Fetching attachment f.pdf..."))
            ;; Elsewhere on the line, the attachment is opened as before.
            (beginning-of-line)
            (search-forward "see")
            (neoment-room-open-attachment)
            (should (neoment-test-message-p "Fetching attachment f.pdf..."))
            (kill-buffer buffer))
          ;; Reveal a spoiler
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create :id "$s" :sender "@a:s"
                                                  :content "[Spoiler](<the end>)"
                                                  :timestamp 1000))))
            (search-forward "Spoi")
            (neoment-room-open-attachment)
            (should (neoment-test-message-p "the end"))
            (should (equal browsed '("https://example.org")))
            (kill-buffer buffer))
          ;; mouse-1 on the link text opens it at the click position.
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create :id "$m" :sender "@a:s"
                                                  :content "[Alice](https://matrix.to/#/@alice:s)"
                                                  :timestamp 1000))))
            (let ((pos (save-excursion (search-forward "Ali"))))
              (should (eq (lookup-key (get-text-property pos 'keymap) [mouse-1])
                          #'neoment-room-open-link-at-mouse))
              (cl-letf (((symbol-function 'mouse-set-point)
                         (lambda (event &rest _) (goto-char (posn-point (event-start event))))))
                (neoment-room-open-link-at-mouse
                 `(mouse-1 (,(selected-window) ,pos (0 . 0) 0)))))
            (should (equal (car browsed) "https://matrix.to/#/@alice:s"))
            (kill-buffer buffer)))
        ;; An mxc emoticon still downloads as before.
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create :id "$e2" :sender "@a:s"
                                                :content "[img: :ok:](mxc://s/ok)"
                                                :timestamp 1000))))
          (search-forward "img")
          (neoment-room-open-attachment)
          (should (neoment-media-test-hashed-p (car (car got)) "_ok_" ".png"))
          (should (equal (plist-get (cadr (car got)) :filename) "_ok_.png"))
          (should (eq (plist-get (cadr (car got)) :origin) 'emoticon))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-open-bare-url ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (browsed nil)
             (neoment-on-open-attachment-function (lambda (path att) (push (list path att) got))))
        (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create :id "$u" :sender "@a:s"
                                                  :content "see https://example.com."
                                                  :timestamp 1000))))
            (search-forward "https://exam")
            (neoment-room-open-attachment)
            (should (equal browsed '("https://example.com")))
            (should-not got)
            (should-not (seq-some (lambda (r) (eq (plist-get r :as) 'file))
                                  neoment-test--requests))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-default-handler ()
  (let (opened played)
    (cl-letf (((symbol-function 'neoment-media--system-open) (lambda (p) (setq opened p)))
              ((symbol-function 'neoment-player-play) (lambda (p) (setq played p))))
      (cl-letf (((symbol-function 'executable-find) (lambda (_) "/usr/bin/mpv"))
                (system-type 'gnu/linux))
        (neoment-media-default-open-handler "/tmp/a.ogg" '(:type audio))
        (should (equal played "/tmp/a.ogg"))
        (should-not opened)
        (neoment-media-default-open-handler "/tmp/a.pdf" '(:type file))
        (should (equal opened "/tmp/a.pdf"))
        (should (equal played "/tmp/a.ogg")))
      (cl-letf (((symbol-function 'executable-find) (lambda (_) nil)))
        (neoment-media-default-open-handler "/tmp/b.ogg" '(:type audio))
        (should (equal opened "/tmp/b.ogg"))
        (should (equal played "/tmp/a.ogg")))
      (setq opened nil)
      (cl-letf (((symbol-function 'executable-find) (lambda (_) "C:/mpv.exe"))
                (system-type 'windows-nt))
        (neoment-media-default-open-handler "/tmp/c.ogg" '(:type audio))
        (should (equal opened "/tmp/c.ogg"))))))

;;;; 8.4 Save

(ert-deftest neoment-media-save-names ()
  (neoment-test-with-temp-dir
    (let ((dir user-emacs-directory))
      (write-region "" nil (expand-file-name "a.png" dir))
      (write-region "" nil (expand-file-name "a(1).png" dir))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (should (equal q "File exists. Overwrite? ")) nil)))
        (should (equal (neoment-media-save-target (expand-file-name "a.png" dir) "x")
                       (expand-file-name "a(2).png" dir))))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
        (should (equal (neoment-media-save-target (expand-file-name "a.png" dir) "x")
                       (expand-file-name "a.png" dir))))
      (should (equal (neoment-media-save-target dir "new.png")
                     (expand-file-name "new.png" dir))))))

(ert-deftest neoment-media-save-attachment ()
  (neoment-media-test
    (save-window-excursion
      (let ((buffer (neoment-media-test-buffer
                     (neoment-message--create :id "$f" :sender "@a:s" :content "doc.pdf"
                                              :timestamp 1000
                                              :attachment '(:type file :filename "doc.pdf"
                                                                  :mxc-url "mxc://s/doc"))))
            (target (expand-file-name "out" user-emacs-directory)))
        (unwind-protect
            (progn
              (make-directory target)
              (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) target)))
                (neoment-room-save-attachment))
              (should (file-exists-p (expand-file-name "doc.pdf" target)))
              (should (neoment-test-message-p
                       (concat "Attachment saved to " (expand-file-name "doc.pdf" target))))
              (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) "")))
                (neoment-room-save-attachment))
              (should (neoment-test-message-p "Save location not provided"))
              (skip-unless (not (memq system-type '(windows-nt ms-dos))))
              ;; A new saved file gets the default mode, not the 0600 of
              ;; the media copy.
              (let ((saved (expand-file-name "new.pdf" target)))
                (with-file-modes #o644
                  (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) saved)))
                    (neoment-room-save-attachment)))
                (should (= (logand #o777 (file-modes saved)) #o644))
                (should (= (logand #o777
                                   (file-modes
                                    (expand-file-name
                                     (neoment-media--file-name "mxc://s/doc" "doc.pdf")
                                     (neoment-storage-media-dir))))
                           #o600))
                ;; Saving over an existing file keeps its mode.
                (set-file-modes saved #o640)
                (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) saved))
                          ((symbol-function 'y-or-n-p) (lambda (_) t)))
                  (neoment-room-save-attachment))
                (should (= (logand #o777 (file-modes saved)) #o640))))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-save-attachment-default-from-body ()
  (neoment-media-test
    (save-window-excursion
      (let ((buffer (neoment-media-test-buffer
                     (neoment-message--create
                      :id "$v" :sender "@a:s" :content "clip.mov" :timestamp 1000
                      :attachment '(:type video :mimetype "video/quicktime"
                                          :mxc-url "mxc://s/v"))))
            (offered nil))
        (cl-letf (((symbol-function 'read-file-name)
                   (lambda (_prompt _dir _default _mustmatch initial &rest _)
                     (setq offered initial)
                     "")))
          (neoment-room-save-attachment))
        (should (equal offered "clip.mov"))
        (kill-buffer buffer)))))

;;;; 8.5 Upload

(ert-deftest neoment-media-upload ()
  (neoment-media-test
    (save-window-excursion
      (let ((file (expand-file-name "report.pdf" user-emacs-directory))
            (buffer (neoment-media-test-buffer
                     (neoment-message--create :id "$x" :sender "@a:s" :content "x" :timestamp 1))))
       (unwind-protect
        (progn
        (write-region "12345" nil file)
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
          (neoment-room-upload))
        (let ((req (seq-find (lambda (r) (string-search "/upload" (plist-get r :url)))
                             neoment-test--requests)))
          (should (eq (plist-get req :method) 'post))
          (should (equal (plist-get req :url) "https://hs.example/_matrix/media/v3/upload"))
          (should (equal (plist-get req :query) '((filename . "report.pdf"))))
          (should (equal (plist-get req :body-file) file))
          (should (equal (plist-get req :content-type) "application/pdf")))
        (let ((compose (current-buffer)))
          (should (equal (buffer-name compose)
                         "*neoment-compose: Sending to dev with the attachment report.pdf*"))
          (should (equal (buffer-local-value 'neoment-compose--attachment compose)
                         (list :filename "report.pdf" :url "mxc://s/up"
                               :mimetype "application/pdf" :size 5)))
          (kill-buffer compose))
        (switch-to-buffer buffer)
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) "/nonexistent/x")))
          (neoment-room-upload))
        (should (neoment-test-message-p "File does not exist: /nonexistent/x")))
        (dolist (b (buffer-list))
          (when (string-prefix-p "*neoment-compose:" (buffer-name b)) (kill-buffer b)))
        (kill-buffer buffer))))))

(ert-deftest neoment-media-upload-given-mimetype ()
  (neoment-media-test
    (let ((file (expand-file-name "picture.bin" user-emacs-directory))
          (result nil))
      (write-region "12345" nil file)
      (neoment-media-upload file (lambda (r) (setq result r)) "image/png")
      (let ((req (car (last neoment-test--requests))))
        (should (equal (plist-get req :content-type) "image/png"))
        (should (equal (plist-get req :body-file) file)))
      (should (equal (plist-get (plist-get result :ok) :mimetype) "image/png"))
      (should (equal (plist-get (plist-get result :ok) :url) "mxc://s/up")))))

(ert-deftest neoment-media-clipboard-errors ()
  (let ((file (make-temp-file "neoment-clip" nil ".png")))
    (unwind-protect
        (progn
          (let ((system-type 'ms-dos))
            (should (equal (neoment-media-clipboard-png file)
                           "Clipboard image upload not supported on this platform")))
          (let ((system-type 'gnu/linux)
                (process-environment (cons "WAYLAND_DISPLAY" process-environment)))
            (cl-letf (((symbol-function 'executable-find) (lambda (_) nil)))
              (should (equal (neoment-media-clipboard-png file)
                             "The 'xclip' command is not available. Install with your package manager.")))
            (cl-letf (((symbol-function 'executable-find) (lambda (_) "/usr/bin/xclip"))
                      ((symbol-function 'neoment-media--run) (lambda (&rest _) '(0 . "TARGETS\nUTF8_STRING"))))
              (should (equal (neoment-media-clipboard-png file) "No image found in clipboard")))
            (cl-letf (((symbol-function 'executable-find) (lambda (_) "/usr/bin/xclip"))
                      ((symbol-function 'neoment-media--run)
                       (lambda (&rest args)
                         (if (member "TARGETS" args) '(0 . "image/png") '(0 . "\211PNG")))))
              (should (null (neoment-media-clipboard-png file)))
              (should (= (file-attribute-size (file-attributes file)) 4)))))
      (delete-file file))))

;;;; Open with

(defvar neoment-media-test--prompts nil
  "(PROMPT FILES) calls of the stubbed `dired-guess-shell-command'.")

(defvar neoment-media-test--runs nil
  "(COMMAND FILES DIRECTORY) calls of the stubbed async runner.")

(defvar neoment-media-test--guess-dirs nil
  "`default-directory' seen by each stubbed `dired-guess-shell-command'.")

(defmacro neoment-media-test-open-with (answer &rest body)
  "Run BODY with dired's prompt answering ANSWER and the runner stubbed.
Prompts go to `neoment-media-test--prompts' and runs to
`neoment-media-test--runs', newest first."
  (declare (indent 1))
  `(let ((neoment-media-test--prompts nil)
         (neoment-media-test--runs nil)
         (neoment-media-test--guess-dirs nil))
     (require 'dired-aux)
     (cl-letf (((symbol-function 'dired-guess-shell-command)
                (lambda (prompt files)
                  (push (list prompt files) neoment-media-test--prompts)
                  (push default-directory neoment-media-test--guess-dirs)
                  ,answer))
               ((symbol-function 'dired-do-async-shell-command)
                (lambda (command _arg files)
                  (push (list command files default-directory)
                        neoment-media-test--runs))))
       ,@body)))

(ert-deftest neoment-media-open-with-prompt-and-run ()
  (neoment-media-test
    (let ((path (expand-file-name "report-abc.pdf" (neoment-storage-media-dir))))
      (neoment-media-test-open-with "zathura"
        (neoment-media--open-with path '(:filename "report.pdf"))
        (should (equal neoment-media-test--prompts
                       (list (list "Open report.pdf with: " (list path)))))
        (should (equal (car (car neoment-media-test--runs)) "zathura"))
        (should (equal (cadr (car neoment-media-test--runs)) (list path)))
        (should (equal (file-name-as-directory (caddr (car neoment-media-test--runs)))
                       (file-name-as-directory (neoment-storage-media-dir))))
        ;; The guess runs in the media directory too, not the buffer's.
        (should (equal neoment-media-test--guess-dirs
                       (list (neoment-storage-media-dir))))
        (should (neoment-test-message-p "Opening attachment report.pdf...")))
      ;; Without :filename, the base name of the path is shown.
      (neoment-media-test-open-with ""
        (neoment-media--open-with path nil)
        (should (equal (car (car neoment-media-test--prompts))
                       "Open report-abc.pdf with: "))
        ;; An empty command runs nothing.
        (should-not neoment-media-test--runs))
      (neoment-media-test-open-with nil
        (neoment-media--open-with path nil)
        (should-not neoment-media-test--runs))
      ;; A busy minibuffer cancels without asking.
      (neoment-media-test-open-with "zathura"
        (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t)))
          (neoment-media--open-with path nil))
        (should-not neoment-media-test--prompts)
        (should-not neoment-media-test--runs)
        (should (neoment-test-message-p "Open with cancelled: minibuffer is busy"))))))

(ert-deftest neoment-media-open-with-attachment ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (neoment-on-open-attachment-function
              (lambda (path att) (push (list path att) got))))
        (neoment-media-test-open-with "zathura"
          (let ((buffer (neoment-media-test-buffer
                         (neoment-message--create
                          :id "$f" :sender "@a:s" :content "report.pdf" :timestamp 1000
                          :attachment '(:type file :filename "report.pdf"
                                              :mxc-url "mxc://s/doc")))))
            (unwind-protect
                (progn
                  (neoment-room-open-attachment-with)
                  (should (neoment-test-message-p "Fetching attachment report.pdf..."))
                  (should (equal (car (car neoment-media-test--prompts))
                                 "Open report.pdf with: "))
                  (let ((run (car neoment-media-test--runs)))
                    (should (equal (car run) "zathura"))
                    (should (neoment-media-test-hashed-p (car (cadr run)) "report" ".pdf"))
                    (should (file-exists-p (car (cadr run)))))
                  (should-not got))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-open-with-download-error ()
  (neoment-media-test
    (save-window-excursion
      (setq neoment-media-test--http (lambda (_) '(:error (:error "boom"))))
      (neoment-media-test-open-with "zathura"
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create
                        :id "$f" :sender "@a:s" :content "report.pdf" :timestamp 1000
                        :attachment '(:type file :filename "report.pdf"
                                            :mxc-url "mxc://s/doc")))))
          (unwind-protect
              (progn
                (neoment-room-open-attachment-with)
                (should (neoment-test-message-p "Error fetching attachment: boom"))
                (should-not neoment-media-test--prompts)
                (should-not neoment-media-test--runs))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-open-with-custom-reaction ()
  (neoment-media-test-images '(("mxc://s/a" . webp))
    (save-window-excursion
      (neoment-media-test-open-with "gimp"
        (let ((buffer (neoment-media-test-buffer
                       (neoment-message--create
                        :id "$c" :sender "@a:s" :content "hi" :timestamp 1000
                        :reactions '(("mxc://s/a" ("$r" . "@b:s")))
                        :reaction-shortcodes '(("mxc://s/a" . ":blob:"))))))
          (unwind-protect
              (progn
                (goto-char (next-single-property-change (point-min) 'neoment-reaction-image))
                (neoment-room-open-attachment-with)
                (should (equal (car (car neoment-media-test--prompts))
                               "Open blob.webp with: "))
                (let ((run (car neoment-media-test--runs)))
                  (should (equal (car run) "gimp"))
                  (should (neoment-media-test-hashed-p (car (cadr run)) "blob" ".webp")))
                (should-not got))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-open-with-no-file ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (browsed nil)
             (neoment-on-open-attachment-function
              (lambda (path att) (push (list path att) got))))
        (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
          (neoment-media-test-open-with "zathura"
            ;; A spoiler
            (let ((buffer (neoment-media-test-buffer
                           (neoment-message--create :id "$s" :sender "@a:s"
                                                    :content "[Spoiler](<the end>)"
                                                    :timestamp 1000))))
              (search-forward "Spoi")
              (neoment-room-open-attachment-with)
              (should (neoment-test-message-p "No file to open here"))
              (should-not (neoment-test-message-p "the end"))
              (kill-buffer buffer))
            ;; A location
            (setq neoment-test--messages nil)
            (let ((buffer (neoment-media-test-buffer
                           (neoment-message--create
                            :id "$l" :sender "@a:s" :content "here" :timestamp 1000
                            :attachment '(:type location :url "https://maps.google.com/?q=1,2")))))
              (neoment-room-open-attachment-with)
              (should (neoment-test-message-p "No file to open here"))
              (kill-buffer buffer))
            ;; A message without attachment
            (let ((buffer (neoment-media-test-buffer
                           (neoment-message--create :id "$t" :sender "@a:s" :content "plain"
                                                    :timestamp 1000))))
              (neoment-room-open-attachment-with)
              (should (neoment-test-message-p "No link or attachment on this message"))
              (kill-buffer buffer))
            (should-not browsed)
            (should-not got)
            (should-not neoment-media-test--prompts)
            (should-not neoment-media-test--runs)
            (should-not (seq-some (lambda (r) (eq (plist-get r :as) 'file))
                                  neoment-test--requests))))))))

(ert-deftest neoment-media-open-with-bare-url ()
  (neoment-media-test
    (save-window-excursion
      (let* ((got nil)
             (browsed nil)
             (neoment-on-open-attachment-function
              (lambda (path att) (push (list path att) got))))
        (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
          (neoment-media-test-open-with "zathura"
            (let ((buffer (neoment-media-test-buffer
                           (neoment-message--create :id "$u" :sender "@a:s"
                                                    :content "see https://example.com."
                                                    :timestamp 1000))))
              (search-forward "https://exam")
              (neoment-room-open-attachment-with)
              (should-not (neoment-test-message-p "No file to open here"))
              (kill-buffer buffer))
            ;; The bare URL, without the trailing period, is run with the program.
            (should (equal neoment-media-test--prompts
                           '(("Open https://example.com with: " ("https://example.com")))))
            (should (equal (car (car neoment-media-test--runs)) "zathura"))
            (should (equal (cadr (car neoment-media-test--runs)) '("https://example.com")))
            (should-not browsed)
            (should-not got)
            (should-not (seq-some (lambda (r) (eq (plist-get r :as) 'file))
                                  neoment-test--requests))))))))

;; Only `shell-command' is stubbed here, so Dired's substitution and
;; quoting really run.
(ert-deftest neoment-media-open-with-shell-command-line ()
  (neoment-media-test
    (save-window-excursion
      (let ((user-emacs-directory
             (file-name-as-directory (expand-file-name "with space" user-emacs-directory))))
        (should (string-search " " (neoment-storage-media-dir)))
        (dolist (case '(("zathura" . "zathura %s")
                        ("cp ? ~/Desktop/" . "cp %s ~/Desktop/")))
          (let ((shell-commands nil)
                (buffer (neoment-media-test-buffer
                         (neoment-message--create
                          :id "$f" :sender "@a:s" :content "report.pdf" :timestamp 1000
                          :attachment '(:type file :filename "report.pdf"
                                              :mxc-url "mxc://s/doc")))))
            (require 'dired-aux)
            (cl-letf (((symbol-function 'dired-guess-shell-command)
                       (lambda (_prompt _files) (car case)))
                      ((symbol-function 'shell-command)
                       (lambda (command &rest _)
                         (push (list command default-directory) shell-commands))))
              (unwind-protect
                  (progn
                    (neoment-room-open-attachment-with)
                    (let ((path (car (directory-files (neoment-storage-media-dir) t
                                                      "\\`report.*\\.pdf\\'"))))
                      (should path)
                      (should (string-search " " path))
                      (should (= (length shell-commands) 1))
                      ;; Dired appends its async suffix, which differs
                      ;; between Emacs versions ("&wait&" in 29.1,
                      ;; "& wait& " later), so only the prefix is exact.
                      (let ((command (car (car shell-commands)))
                            (expected (format (cdr case) (shell-quote-argument path))))
                        (should (string-prefix-p expected command))
                        (should (string-match-p "\\` *& *wait& *\\'"
                                                (substring command (length expected)))))
                      (should (equal (cadr (car shell-commands))
                                     (neoment-storage-media-dir)))))
                (kill-buffer buffer)))))))))

(ert-deftest neoment-media-open-with-emoticon ()
  (neoment-media-test-images '(("mxc://s/party" . gif))
    (save-window-excursion
      (let ((origins nil)
            (open-with (symbol-function 'neoment-media--open-with)))
        (neoment-media-test-open-with "gimp"
          (cl-letf (((symbol-function 'neoment-media--open-with)
                     (lambda (path attachment)
                       (push (plist-get attachment :origin) origins)
                       (funcall open-with path attachment))))
            (let ((buffer (neoment-media-test-buffer
                           (neoment-message--create :id "$e" :sender "@a:s"
                                                    :content "x [img: party](mxc://s/party)"
                                                    :timestamp 1000))))
              (unwind-protect
                  (progn
                    (search-forward "[img")
                    (should (get-text-property (point) 'neoment-emoticon))
                    (neoment-room-open-attachment-with)
                    (should (equal origins '(emoticon)))
                    (should (equal (car (car neoment-media-test--prompts))
                                   "Open party.gif with: "))
                    (let ((run (car neoment-media-test--runs)))
                      (should (equal (car run) "gimp"))
                      (should (neoment-media-test-hashed-p (car (cadr run)) "party" ".gif")))
                    (should-not got))
                (kill-buffer buffer)))))))))

;;;; Custom reaction images

(defconst neoment-media-test-png
  (base64-decode-string
   "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")
  "A 1x1 PNG.")

(ert-deftest neoment-media-reaction-image-sizing ()
  ;; `create-image' needs real PNG support, which Emacs builds without a
  ;; window system lack.
  (skip-unless (image-type-available-p 'png))
  (neoment-test-with-temp-dir
    (let ((png (expand-file-name "image-png" user-emacs-directory))
          (text (expand-file-name "image-text" user-emacs-directory)))
      (let ((coding-system-for-write 'binary))
        (with-temp-file png (set-buffer-multibyte nil) (insert neoment-media-test-png))
        (with-temp-file text (insert "not an image")))
      (with-temp-buffer
        (cl-letf (((symbol-function 'image-type-available-p) (lambda (type) (eq type 'png)))
                  ((symbol-function 'image-size) (lambda (&rest _) '(1 . 1))))
          (let ((image (neoment-media--reaction-image png "mxc://s/a" (selected-window))))
            (should (eq (car image) 'image))
            (should (= (plist-get (cdr image) :height) (window-default-font-height)))
            (should (= (plist-get (cdr image) :max-width) (* 4 (window-font-width))))
            (should (eq (plist-get (cdr image) :ascent) 'center))
            ;; Re-renders reuse the same image.
            (should (eq (neoment-media--reaction-image png "mxc://s/a" (selected-window))
                        image))
            ;; A new line height (e.g. `text-scale-mode') sizes it again.
            (cl-letf (((symbol-function 'window-default-font-height) (lambda (&rest _) 99)))
              (let ((big (neoment-media--reaction-image png "mxc://s/a" (selected-window))))
                (should-not (eq big image))
                (should (= (plist-get (cdr big) :height) 99)))))
          ;; A file Emacs cannot show gives no image.
          (should-not (neoment-media--reaction-image text "mxc://s/b" (selected-window))))
        ;; Nor does a known type without support (e.g. WebP).
        (cl-letf (((symbol-function 'image-type-available-p) #'ignore))
          (should-not (neoment-media--reaction-image png "mxc://s/c" (selected-window))))))))

(defvar neoment-media-test--reaction-requests nil
  "Pending (MXC . CALLBACK) reaction image requests, newest first.")

(defvar neoment-media-test--echoed nil
  "Texts sent to `message' during `neoment-media-test-reactions'.")

(defmacro neoment-media-test-reactions (mode &rest body)
  "Run BODY with stubbed reaction image downloads.
With MODE `hit', every request answers at once with a cached file; with
`pending', requests wait in `neoment-media-test--reaction-requests'.
Messages go to `neoment-media-test--echoed'."
  (declare (indent 1))
  `(let ((neoment-media-test--reaction-requests nil)
         (neoment-media-test--echoed nil)
         (neoment-media--failed-reaction-images (make-hash-table :test 'equal)))
     (cl-letf (((symbol-function 'neoment-media-image-file)
                (lambda (mxc callback)
                  (push (cons mxc callback) neoment-media-test--reaction-requests)
                  (when (eq ,mode 'hit)
                    (funcall callback (list :ok "/cache/image-x")))))
               ((symbol-function 'image-type-from-file-header) (lambda (_) 'png))
               ((symbol-function 'image-type-available-p) (lambda (_) t))
               ((symbol-function 'message)
                (lambda (fmt &rest args)
                  (push (apply #'format fmt args) neoment-media-test--echoed))))
       ,@body)))

(defun neoment-media-test-reaction-messages ()
  "Add `$a' and return `$b', both with the custom reaction mxc://s/a.
`$a' also has a 👍, and `$b' has two reactions."
  (puthash "$a" (neoment-message--create
                 :id "$a" :sender "@a:s" :content "first" :timestamp 1000
                 :reactions '(("mxc://s/a" ("$r1" . "@b:s")) ("👍" ("$r2" . "@b:s")))
                 :reaction-shortcodes '(("mxc://s/a" . "party")))
           (neoment-room-messages (neoment-get-room "!r:s")))
  (neoment-message--create
   :id "$b" :sender "@b:s" :content "second" :timestamp 2000
   :reactions '(("mxc://s/a" ("$r3" . "@a:s") ("$r4" . "@c:s")))
   :reaction-shortcodes '(("mxc://s/a" . "party"))))

(defun neoment-media-test-label-displays ()
  "Return the display property of each `:party:' label in the buffer."
  (let ((displays nil))
    (save-excursion
      (goto-char (point-min))
      (while (search-forward ":party:" nil t)
        (let ((start (match-beginning 0)))
          (should (equal (get-text-property start 'neoment-reaction-image) "mxc://s/a"))
          (should (eq (get-text-property start 'display)
                      (get-text-property (1- (point)) 'display)))
          (push (get-text-property start 'display) displays))))
    (nreverse displays)))

(ert-deftest neoment-media-reaction-images-from-cache ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-reactions 'hit
          (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
            (unwind-protect
                (progn
                  ;; One request for the key, however many bubbles use it.
                  (should (equal (mapcar #'car neoment-media-test--reaction-requests)
                                 '("mxc://s/a")))
                  (let ((displays (neoment-media-test-label-displays)))
                    (should (= (length displays) 2))
                    (should (eq (car (car displays)) 'image))
                    (should (eq (car displays) (cadr displays))))
                  ;; Not on the count, nor on other bubbles.
                  (goto-char (point-min))
                  (search-forward ":party: 2")
                  (should-not (get-text-property (- (point) 2) 'display))
                  (should-not (get-text-property (- (point) 1) 'display))
                  (goto-char (point-min))
                  (search-forward "👍")
                  (should-not (get-text-property (match-beginning 0) 'display))
                  ;; The label stays in the text, so search finds it.
                  (goto-char (point-min))
                  (should (search-forward "party" nil t))
                  (should-not neoment-media-test--echoed))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-reaction-images-follow-text-scale ()
  "Scaling the text sizes the reaction images to the new line height."
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-reactions 'hit
          (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
            (unwind-protect
                (progn
                  (should (memq #'neoment-media--rescale-reaction-images text-scale-mode-hook))
                  (should (= (plist-get (cdr (car (neoment-media-test-label-displays))) :height)
                             16))
                  (cl-letf (((symbol-function 'window-default-font-height) (lambda (&rest _) 24)))
                    (run-hooks 'text-scale-mode-hook))
                  (let ((displays (neoment-media-test-label-displays)))
                    (should (= (length displays) 2))
                    (dolist (image displays)
                      (should (= (plist-get (cdr image) :height) 24)))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-reaction-images-arrive-later ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-reactions 'pending
          (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
            (unwind-protect
                (progn
                  (should (= (length neoment-media-test--reaction-requests) 1))
                  (should-not (seq-some #'identity (neoment-media-test-label-displays)))
                  (goto-char (point-min))
                  (search-forward "second")
                  (let ((pt (point))
                        (start (window-start))
                        (modified (buffer-modified-p))
                        (text (buffer-substring-no-properties (point-min) (point-max))))
                    (funcall (cdr (car neoment-media-test--reaction-requests))
                             (list :ok "/cache/image-x"))
                    (should (seq-every-p #'identity (neoment-media-test-label-displays)))
                    (should (= (point) pt))
                    (should (= (window-start) start))
                    (should (eq (buffer-modified-p) modified))
                    (should (equal (buffer-substring-no-properties (point-min) (point-max))
                                   text))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-reaction-images-stale-callback ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-reactions 'pending
          (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
            (unwind-protect
                (progn
                  (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
                    (neoment-room-render-buffer))
                  (should (= (length neoment-media-test--reaction-requests) 2))
                  ;; The first render's download finishes late: nothing changes.
                  (funcall (cdr (cadr neoment-media-test--reaction-requests))
                           (list :ok "/cache/image-x"))
                  (should-not (seq-some #'identity (neoment-media-test-label-displays)))
                  ;; The current render's request shows the image.
                  (funcall (cdr (car neoment-media-test--reaction-requests))
                           (list :ok "/cache/image-x"))
                  (should (seq-every-p #'identity (neoment-media-test-label-displays))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-reaction-images-fallbacks ()
  (neoment-media-test
    (save-window-excursion
      ;; Download fails: the label stays and nothing is echoed.
      (neoment-media-test-gui
        (neoment-media-test-reactions 'pending
          (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
            (funcall (cdr (car neoment-media-test--reaction-requests))
                     (list :error '(:status 404)))
            (should (equal (neoment-media-test-label-displays) '(nil nil)))
            (should-not neoment-media-test--echoed)
            (kill-buffer buffer))))
      ;; The request itself signals: still quiet.
      (neoment-media-test-gui
        (neoment-media-test-reactions 'hit
          (cl-letf (((symbol-function 'neoment-media-image-file)
                     (lambda (&rest _) (error "No client"))))
            (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
              (should (equal (neoment-media-test-label-displays) '(nil nil)))
              (should-not neoment-media-test--echoed)
              (kill-buffer buffer)))))
      ;; Unsupported format, or an image that cannot be created.
      (dolist (stub (list (cons 'image-type-available-p #'ignore)
                          (cons 'create-image (lambda (&rest _) (error "Bad image")))))
        (neoment-media-test-gui
          (neoment-media-test-reactions 'hit
            (cl-letf (((symbol-function (car stub)) (cdr stub)))
              (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
                (should (equal (neoment-media-test-label-displays) '(nil nil)))
                (should-not neoment-media-test--echoed)
                (kill-buffer buffer))))))
      ;; Terminal frame: no request.
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
        (neoment-media-test-reactions 'hit
          (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
            (should-not neoment-media-test--reaction-requests)
            (should (equal (neoment-media-test-label-displays) '(nil nil)))
            (kill-buffer buffer))))
      ;; Option off: no request, even in a GUI frame.
      (let ((neoment-reaction-images nil))
        (neoment-media-test-gui
          (neoment-media-test-reactions 'hit
            (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
              (should-not neoment-media-test--reaction-requests)
              (should (equal (neoment-media-test-label-displays) '(nil nil)))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-reaction-image-broken-file ()
  "A file whose header looks fine but whose data does not load keeps the label.
The result is remembered, so later renders do not load it again."
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-gui
        (neoment-media-test-reactions 'hit
          (let ((loads 0))
            (cl-letf (((symbol-function 'image-size)
                       (lambda (&rest _) (cl-incf loads) (error "Invalid image"))))
              (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
                (unwind-protect
                    (progn
                      (should (equal (neoment-media-test-label-displays) '(nil nil)))
                      (should (= loads 1))
                      (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
                        (neoment-room-render-buffer))
                      (should (equal (neoment-media-test-label-displays) '(nil nil)))
                      (should (= loads 1))
                      (should-not neoment-media-test--echoed))
                  (kill-buffer buffer))))))))))

(ert-deftest neoment-media-reaction-image-permanent-failure-remembered ()
  "A 4xx download failure is not requested again; transient ones are."
  (dolist (case '(((:status 404) . t) ((:status 403) . t)
                  ((:status 429) . nil) ((:status 408) . nil)
                  ((:status 502) . nil) ((:status nil :curl-code 7) . nil)))
    (neoment-media-test
      (save-window-excursion
        (neoment-media-test-gui
          (neoment-media-test-reactions 'pending
            (let ((buffer (neoment-media-test-buffer (neoment-media-test-reaction-messages))))
              (unwind-protect
                  (progn
                    (should (= (length neoment-media-test--reaction-requests) 1))
                    (funcall (cdr (car neoment-media-test--reaction-requests))
                             (list :error (car case)))
                    (setq neoment-media-test--reaction-requests nil)
                    (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
                      (neoment-room-render-buffer))
                    (should (equal (null neoment-media-test--reaction-requests)
                                   (cdr case)))
                    ;; A text-scale change does not retry it either.
                    (when (cdr case)
                      (run-hooks 'text-scale-mode-hook)
                      (should-not neoment-media-test--reaction-requests))
                    ;; Shutdown forgets it, for the next session.
                    (neoment-media-shutdown)
                    (should (zerop (hash-table-count
                                    neoment-media--failed-reaction-images))))
                (kill-buffer buffer)))))))))

;;;; 8.6 Popups

(ert-deftest neoment-media-popup-text ()
  (let ((neoment--client nil)
        (neoment--room-id "!r:s"))
    (neoment-test-new-client)
    (neoment-test-set-member-name "!r:s" "@a:s" "Alice")
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (let ((text (neoment-media-popup-text
                 (list 'neoment-reaction '(:key "😄" :senders ("@a:s" "@b:s"))))))
      (should (equal (substring-no-properties text)
                     "😄 :grinning_face_with_smiling_eyes:\n\nAlice\nBob"))
      (should (eq (get-text-property 0 'face text) 'bold)))
    (should (equal (substring-no-properties
                    (neoment-media-popup-text (list 'neoment-reaction '(:key "custom" :senders ("@a:s")))))
                   "custom\n\nAlice"))
    (should (equal (substring-no-properties
                    (neoment-media-popup-text (list 'neoment-emoticon '(:title ":party:" :url "mxc://s/p"))))
                   ":party:"))
    (should-not (neoment-media-popup-text nil))
    ;; Without posframe or a GUI frame the text goes to the echo area.
    (with-temp-buffer
      (insert "x")
      (put-text-property 1 2 'neoment-reaction '(:key "custom" :senders ("@a:s")))
      (goto-char 1)
      (let ((shown nil))
        (cl-letf (((symbol-function 'message) (lambda (_fmt text) (setq shown text))))
          (neoment-media--show-popup (current-buffer) 1))
        (should (equal (substring-no-properties shown) "custom\n\nAlice"))))))

;; Custom reactions show their shortcode, never their mxc URL.
(ert-deftest neoment-media-popup-text-custom-reaction ()
  (let ((neoment--client nil)
        (neoment--room-id "!r:s"))
    (neoment-test-new-client)
    (neoment-test-set-member-name "!r:s" "@a:s" "Alice")
    (dolist (case '((:key "mxc://s/a" :senders ("@a:s") :shortcode "party")
                    (:key "mxc://s/a" :senders ("@a:s") :shortcode ":party:")))
      (let ((text (neoment-media-popup-text (list 'neoment-reaction case))))
        (should (equal (substring-no-properties text) ":party:\n\nAlice"))
        (should (eq (get-text-property 0 'face text) 'bold))))
    (should (equal (substring-no-properties
                    (neoment-media-popup-text
                     (list 'neoment-reaction
                           '(:key "mxc://s/a" :senders ("@a:s")
                                  :shortcode "this_is_a_very_long_emote_name"))))
                   ":this_is_a_very_long_emote_name:\n\nAlice"))
    (should (equal (substring-no-properties
                    (neoment-media-popup-text
                     (list 'neoment-reaction '(:key "mxc://s/a" :senders ("@a:s")))))
                   "Custom emoji\n\nAlice"))
    ;; The echo area, used without posframe or a GUI frame.
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
      (should (equal (substring-no-properties
                      (neoment-media-test-echo
                       '(neoment-reaction (:key "mxc://s/a" :senders ("@a:s") :shortcode "party"))
                       t))
                     ":party:\n\nAlice"))
      (should (equal (substring-no-properties
                      (neoment-media-test-echo
                       '(neoment-reaction (:key "mxc://s/a" :senders ("@a:s")))
                       t))
                     "Custom emoji\n\nAlice")))
    ;; The posframe popup.
    (dolist (case '(((:key "mxc://s/a" :senders ("@a:s") :shortcode "party") . ":party:")
                    ((:key "mxc://s/a" :senders ("@a:s")) . "Custom emoji")))
      (let ((shown nil)
            (had-posframe (featurep 'posframe)))
        (unless had-posframe (provide 'posframe))
        (unwind-protect
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'posframe-show)
                   (lambda (_buffer &rest args) (push (plist-get args :string) shown)))
                  ((symbol-function 'neoment-media-image-file) #'ignore))
          (with-temp-buffer
            (insert "x")
            (put-text-property 1 2 'neoment-reaction (car case))
            (goto-char 1)
            (neoment-media--show-popup (current-buffer) 1)))
          (unless had-posframe (setq features (delq 'posframe features))))
        (should (equal (mapcar #'substring-no-properties shown)
                       (list (concat (cdr case) "\n\nAlice"))))
        (should-not (string-search "mxc://" (car shown)))))))

(ert-deftest neoment-media-popup-animates-custom-reaction ()
  (dolist (stop (list #'neoment-media--hide-popup #'neoment-media-shutdown))
    (let ((neoment--client nil)
          (neoment--room-id "!r:s")
          (neoment-media--popup nil)
          (neoment-media--popup-image nil)
          (had-posframe (featurep 'posframe))
          (animated nil)
          (timer (run-at-time 3600 nil #'ignore)))
      (neoment-test-new-client)
      (unless had-posframe (provide 'posframe))
      (unwind-protect
          (neoment-media-test-gui
            (cl-letf (((symbol-function 'posframe-show) #'ignore)
                      ((symbol-function 'posframe-hide) #'ignore)
                      ((symbol-function 'neoment-media-image-file)
                       (lambda (_mxc callback) (funcall callback '(:ok "/cache/image-x"))))
                      ((symbol-function 'image-multi-frame-p) (lambda (_) '(2 . 0.1)))
                      ((symbol-function 'image-animate)
                       (lambda (image index limit) (push (list image index limit) animated)))
                      ((symbol-function 'image-animate-timer)
                       (lambda (image) (and (eq image neoment-media--popup-image) timer))))
              (with-temp-buffer
                (insert "x")
                (put-text-property 1 2 'neoment-reaction
                                   '(:key "mxc://s/a" :senders ("@a:s") :shortcode "party"))
                (set-window-buffer nil (current-buffer))
                (goto-char 1)
                (neoment-media--show-popup (current-buffer) 1)
                (should (= (length animated) 1))
                (should (equal (cdr (car animated)) '(0 t)))
                (should (eq neoment-media--popup-image (car (car animated))))
                (should (memq timer timer-list))
                (funcall stop)
                (should-not (memq timer timer-list))
                (should-not neoment-media--popup-image))))
        (cancel-timer timer)
        (unless had-posframe (setq features (delq 'posframe features)))))))

;; Reaction senders are named as in the room of the buffer (issue #35).
(ert-deftest neoment-media-popup-text-uses-room-name ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-set-member-name "!a:s" "@b:s" "Bob A")
    (neoment-test-set-member-name "!b:s" "@b:s" "Bob B" 5)
    (dolist (case '(("!a:s" . "Bob A") ("!b:s" . "Bob B")))
      (with-temp-buffer
        (setq neoment--room-id (car case))
        (should (equal (substring-no-properties
                        (neoment-media-popup-text
                         (list 'neoment-reaction '(:key "x" :senders ("@b:s")))))
                       (concat "x\n\n" (cdr case))))))))

;;;; Link URL at point

(ert-deftest neoment-media-link-echo-text ()
  (should (equal (neoment-media-link-echo-text '(neoment-link "https://example.org"))
                 "https://example.org"))
  (should (equal (neoment-media-link-echo-text '(neoment-link "https://matrix.to/#/@alice:s"))
                 "https://matrix.to/#/@alice:s"))
  (should-not (neoment-media-link-echo-text '(neoment-link "the end" neoment-spoiler t)))
  (should-not (neoment-media-link-echo-text
               '(neoment-link "mxc://s/p" neoment-emoticon (:title ":party:" :url "mxc://s/p"))))
  (should-not (neoment-media-link-echo-text '(face bold)))
  (should-not (neoment-media-link-echo-text nil)))

(defun neoment-media-test-rendered-props (body word)
  "Render a message with BODY and return the text properties at WORD."
  (let ((room (neoment-get-room "!r:s")))
    (puthash "$l" (neoment-message--create :id "$l" :sender "@a:s" :content body
                                           :timestamp 1000)
             (neoment-room-messages room))
    (let ((text (neoment-room-render "!r:s")))
      (text-properties-at (string-search word text) text))))

(ert-deftest neoment-media-link-echo-text-rendered ()
  (neoment-media-test
    (should (equal (neoment-media-link-echo-text
                    (neoment-media-test-rendered-props "see [docs](https://example.org)" "docs"))
                   "https://example.org"))
    (should (equal (neoment-media-link-echo-text
                    (neoment-media-test-rendered-props "see https://example.com now"
                                                       "example.com"))
                   "https://example.com"))
    (should-not (neoment-media-link-echo-text
                 (neoment-media-test-rendered-props "[Spoiler](<the end>)" "Spoiler")))))

(defun neoment-media-test-echo (props &optional logged-ok)
  "Call the popup on a character with PROPS and return the shown text.
Also check that *Messages* gains no line, unless LOGGED-OK."
  (with-temp-buffer
    (insert "x")
    (add-text-properties 1 2 props)
    (goto-char 1)
    (let ((shown nil)
          (logged (with-current-buffer (messages-buffer) (buffer-size))))
      (cl-letf (((symbol-function 'message)
                 (lambda (fmt &rest args)
                   (setq shown (apply #'format fmt args))
                   (when message-log-max
                     (with-current-buffer (messages-buffer)
                       (let ((inhibit-read-only t))
                         (goto-char (point-max))
                         (insert shown "\n")))))))
        (neoment-media--show-popup (current-buffer) 1))
      (unless logged-ok
        (should (= logged (with-current-buffer (messages-buffer) (buffer-size)))))
      shown)))

(ert-deftest neoment-media-link-at-point-echo ()
  (should (equal (neoment-media-test-echo '(neoment-link "https://example.org"
                                                         help-echo "https://example.org"))
                 "https://example.org"))
  (should (equal (neoment-media-test-echo '(neoment-link "https://matrix.to/#/@alice:s"))
                 "https://matrix.to/#/@alice:s"))
  ;; No posframe for links, even in a GUI frame.
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
            ((symbol-function 'posframe-show) (lambda (&rest _) (error "Posframe used"))))
    (should (equal (neoment-media-test-echo '(neoment-link "https://example.org"))
                   "https://example.org")))
  ;; Not while the minibuffer is active.
  (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
    (should-not (neoment-media-test-echo '(neoment-link "https://example.org")))))

(ert-deftest neoment-media-link-at-point-special-cases ()
  ;; A spoiler shows nothing.
  (should-not (neoment-media-test-echo '(neoment-link "the end" neoment-spoiler t)))
  ;; Plain text shows nothing.
  (should-not (neoment-media-test-echo '(face bold)))
  ;; An emoticon link keeps its popup text, not the mxc:// URL.
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
    (should (equal (neoment-media-test-echo
                    '(neoment-link "mxc://s/p" neoment-emoticon (:title ":party:" :url "mxc://s/p"))
                    t)
                   ":party:"))))

;;;; Showing from post-command-hook (issue #246)

(defvar neoment-media-test--log nil
  "Calls recorded by `neoment-media-test-hook', newest first.")

(defmacro neoment-media-test-hook (gui &rest body)
  "Run BODY in a room-like buffer with recorded popup calls.
GUI non-nil makes the frame graphical.  Timers signal, so any popup
timer fails the test.  `posframe-show', `posframe-hide' and `message'
push (NAME . ARGS) to `neoment-media-test--log'.  The variables
`pending' and `current' control `input-pending-p' and `current-message'."
  (declare (indent 1))
  `(let ((neoment--client nil)
         (neoment--room-id "!r:s")
         (neoment-media--last-echo nil)
         (neoment-media--popup nil)
         (neoment-media--popup-image nil)
         (neoment-media-test--log nil)
         (pending nil)
         (current nil)
         (had-posframe (featurep 'posframe)))
     (neoment-test-new-client)
     (neoment-test-set-member-name "!r:s" "@a:s" "Alice")
     (unless had-posframe (provide 'posframe))
     (unwind-protect
         (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) ,gui))
                   ((symbol-function 'run-with-idle-timer)
                    (lambda (&rest _) (error "Idle timer started")))
                   ((symbol-function 'run-at-time)
                    (lambda (&rest _) (error "Timer started")))
                   ((symbol-function 'input-pending-p) (lambda (&rest _) pending))
                   ((symbol-function 'current-message) (lambda () current))
                   ((symbol-function 'active-minibuffer-window) #'ignore)
                   ((symbol-function 'posframe-show)
                    (lambda (&rest args) (push (cons 'show args) neoment-media-test--log)))
                   ((symbol-function 'posframe-hide)
                    (lambda (&rest args) (push (cons 'hide args) neoment-media-test--log)))
                   ((symbol-function 'neoment-media-image-file) #'ignore)
                   ((symbol-function 'message)
                    (lambda (fmt &rest args)
                      (let ((text (and fmt (apply #'format fmt args))))
                        (push (list 'message text message-log-max) neoment-media-test--log)
                        (setq current text)))))
           (with-temp-buffer
             (insert "plain " "R" " " "L" " " "M")
             (put-text-property 7 8 'neoment-reaction '(:key "x" :senders ("@a:s")))
             (put-text-property 9 10 'neoment-link "https://example.org")
             (put-text-property 11 12 'neoment-reaction
                                '(:key "mxc://s/a" :senders ("@a:s") :shortcode "party"))
             (get-buffer-create neoment-media--posframe-buffer)
             (set-window-buffer nil (current-buffer))
             (goto-char 1)
             ,@body))
       (when (get-buffer neoment-media--posframe-buffer)
         (kill-buffer neoment-media--posframe-buffer))
       (unless had-posframe (setq features (delq 'posframe features))))))

(defun neoment-media-test-calls (name)
  "Return the recorded calls named NAME, oldest first."
  (nreverse (seq-filter (lambda (call) (eq (car call) name)) neoment-media-test--log)))

(defun neoment-media-test-land (pos)
  "Move point to POS and run the popup hook function, as a command would."
  (goto-char pos)
  (neoment-media--post-command))

(ert-deftest neoment-media-post-command-shows-posframe-at-once ()
  (neoment-media-test-hook t
    (neoment-media-test-land 7)
    (let ((shows (neoment-media-test-calls 'show)))
      (should (= (length shows) 1))
      (should (equal (substring-no-properties (plist-get (cddr (car shows)) :string))
                     "x\n\nAlice")))
    (should-not (neoment-media-test-calls 'message))
    ;; Moving to plain text hides it once and shows nothing.
    (neoment-media-test-land 2)
    (should (= (length (neoment-media-test-calls 'hide)) 1))
    (should (= (length (neoment-media-test-calls 'show)) 1))
    (neoment-media-test-land 3)
    (should (= (length (neoment-media-test-calls 'hide)) 1))))

(ert-deftest neoment-media-post-command-terminal-echo ()
  (neoment-media-test-hook nil
    (neoment-media-test-land 7)
    (let ((messages (neoment-media-test-calls 'message)))
      (should (= (length messages) 1))
      (should (equal (substring-no-properties (nth 1 (car messages))) "x\n\nAlice"))
      (should-not (nth 2 (car messages))))
    (should-not (neoment-media-test-calls 'show))))

(ert-deftest neoment-media-post-command-link-echo ()
  (neoment-media-test-hook t
    (let ((logged (with-current-buffer (messages-buffer) (buffer-size))))
      (neoment-media-test-land 9)
      (should (equal (neoment-media-test-calls 'message)
                     '((message "https://example.org" nil))))
      (should-not (neoment-media-test-calls 'show))
      (should (= logged (with-current-buffer (messages-buffer) (buffer-size)))))
    ;; A command that leaves point on the link does not echo it again.
    (setq current "Copied")
    (neoment-media--post-command)
    (should (= (length (neoment-media-test-calls 'message)) 1))
    (should (equal current "Copied"))))

(ert-deftest neoment-media-post-command-plain-text-is-quiet ()
  (neoment-media-test-hook t
    (neoment-media-test-land 2)
    (neoment-media-test-land 4)
    (should-not neoment-media-test--log)
    (should-not neoment-media--popup)))

(ert-deftest neoment-media-post-command-skips-while-input-pending ()
  (neoment-media-test-hook t
    (setq pending t)
    (neoment-media-test-land 7)
    (should-not (neoment-media-test-calls 'show))
    (should-not neoment-media--popup)
    (setq pending nil)
    (neoment-media--post-command)
    (should (= (length (neoment-media-test-calls 'show)) 1))))

(ert-deftest neoment-media-post-command-skips-in-keyboard-macro ()
  (neoment-media-test-hook t
    (let ((executing-kbd-macro "n"))
      (neoment-media-test-land 7)
      (neoment-media-test-land 9))
    (should-not neoment-media-test--log)))

(ert-deftest neoment-media-post-command-reports-errors ()
  (neoment-media-test-hook t
    ;; ERT on Emacs 29 binds `debug-on-error', which
    ;; `condition-case-unless-debug' would let through.
    (let ((debug-on-error nil))
      (cl-letf (((symbol-function 'posframe-show) (lambda (&rest _) (error "Boom"))))
        (neoment-media-test-land 7)))
    (should (equal (mapcar #'cadr (neoment-media-test-calls 'message))
                   '("neoment: popup failed: Boom")))))

(ert-deftest neoment-media-post-command-keeps-command-message ()
  ;; A link and a terminal reaction keep the command's message.
  (dolist (case '((nil . 9) (nil . 7) (t . 9)))
    (neoment-media-test-hook (car case)
      (goto-char (cdr case))
      (setq current "Mark set")
      (neoment-media--post-command)
      (should-not (neoment-media-test-calls 'message))
      (should (equal current "Mark set"))))
  ;; A posframe is still shown.
  (neoment-media-test-hook t
    (goto-char 7)
    (setq current "Mark set")
    (neoment-media--post-command)
    (should (= (length (neoment-media-test-calls 'show)) 1))
    (should (equal current "Mark set")))
  ;; Our own previous URL is replaced by the next one.
  (neoment-media-test-hook nil
    (neoment-media-test-land 9)
    (neoment-media-test-land 7)
    (should (equal (mapcar (lambda (c) (substring-no-properties (cadr c)))
                           (neoment-media-test-calls 'message))
                   '("https://example.org" "x\n\nAlice")))))

(ert-deftest neoment-media-popup-skips-failed-reaction-image ()
  (neoment-media-test-hook t
    (let ((fetched nil)
          (neoment-media--failed-reaction-images (make-hash-table :test 'equal)))
      (puthash "mxc://s/a" t neoment-media--failed-reaction-images)
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (mxc _callback) (push mxc fetched))))
        (neoment-media-test-land 11))
      (should-not fetched)
      (should (equal (substring-no-properties
                      (plist-get (cddr (car (neoment-media-test-calls 'show))) :string))
                     ":party:\n\nAlice")))))

(ert-deftest neoment-media-popup-late-image-after-hide ()
  (neoment-media-test-hook t
    (let ((callback nil))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc cb) (setq callback cb))))
        (neoment-media-test-land 11)
        (neoment-media-test-land 2)
        ;; Back on the reaction with input pending: nothing is shown.
        (setq pending t)
        (neoment-media-test-land 11)
        (neoment-media-test-gui
          (funcall callback '(:ok "/cache/image-x"))))
      (should (= (length (neoment-media-test-calls 'show)) 1)))))

(ert-deftest neoment-media-popup-image-keeps-border ()
  (neoment-media-test-hook t
    (cl-letf (((symbol-function 'neoment-media-image-file)
               (lambda (_mxc callback) (funcall callback '(:ok "/cache/image-x"))))
              ((symbol-function 'image-multi-frame-p) #'ignore))
      (neoment-media-test-gui
        (neoment-media-test-land 11)))
    (let ((shows (neoment-media-test-calls 'show)))
      (should (= (length shows) 2))
      (dolist (call shows)
        (let ((args (cddr call)))
          (should (eql (plist-get args :border-width) 1))
          (should (eql (plist-get args :internal-border-width) 1))
          (should (eql (plist-get args :position) 11))))
      (should (string-search "\n" (plist-get (cddr (cadr shows)) :string))))))

;; plz calls back in the curl process buffer, not the room buffer.
(ert-deftest neoment-media-popup-image-callback-from-other-buffer ()
  (neoment-media-test-hook t
    (let ((callback nil))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc cb) (setq callback cb)))
                ((symbol-function 'image-multi-frame-p) #'ignore))
        (neoment-media-test-land 11)
        (neoment-media-test-gui
          (with-temp-buffer (funcall callback '(:ok "/cache/image-x")))))
      (let ((shows (neoment-media-test-calls 'show)))
        (should (= (length shows) 2))
        (should (string-search "\n" (plist-get (cddr (cadr shows)) :string)))))))

(ert-deftest neoment-media-popup-image-callback-after-move ()
  ;; Point moved off, or the selected window shows another buffer.
  (dolist (move (list (lambda () (goto-char 2))
                      (lambda () (set-window-buffer nil (get-buffer-create " *neoment-other*")))))
    (neoment-media-test-hook t
      (let ((callback nil))
        (cl-letf (((symbol-function 'neoment-media-image-file)
                   (lambda (_mxc cb) (setq callback cb)))
                  ((symbol-function 'image-multi-frame-p) #'ignore))
          (neoment-media-test-land 11)
          (funcall move)
          (neoment-media-test-gui
            (with-temp-buffer (funcall callback '(:ok "/cache/image-x")))))
        (should (= (length (neoment-media-test-calls 'show)) 1)))))
  (kill-buffer " *neoment-other*"))

(ert-deftest neoment-media-popup-stays-within-one-reaction ()
  (neoment-media-test-hook t
    (goto-char (point-max))
    (insert " " (propertize "👍 2" 'neoment-reaction '(:key "👍" :senders ("@a:s"))))
    (let ((start (- (point-max) 3)))
      (neoment-media-test-land start)
      (neoment-media-test-land (1+ start))
      (neoment-media-test-land (+ 2 start))
      (should (= (length (neoment-media-test-calls 'show)) 1))
      (should-not (neoment-media-test-calls 'hide))
      ;; Another reaction hides it and shows the new one at once.
      (neoment-media-test-land 7)
      (should (= (length (neoment-media-test-calls 'hide)) 1))
      (should (= (length (neoment-media-test-calls 'show)) 2))
      ;; The same holds for a link.
      (put-text-property 9 11 'neoment-link "https://example.org")
      (neoment-media-test-land 9)
      (neoment-media-test-land 10)
      (should (= (length (neoment-media-test-calls 'message)) 1)))))

(ert-deftest neoment-media-popup-hides-in-other-buffer ()
  (neoment-media-test-hook t
    (let ((room (current-buffer)))
      (neoment-media-test-land 7)
      (let ((hidehandler (plist-get (cddr (car (neoment-media-test-calls 'show)))
                                    :hidehandler)))
        ;; Still in the room: kept.
        (should-not (funcall hidehandler nil))
        ;; Another room buffer at the same position counts as a move.
        (with-temp-buffer
          (insert-buffer-substring room)
          (neoment-media-test-land 7)
          (should (= (length (neoment-media-test-calls 'hide)) 1))
          (should (= (length (neoment-media-test-calls 'show)) 2))
          (should (eq (car neoment-media--popup) (current-buffer))))
        ;; A buffer without the hook: the posframe hides itself.
        (should neoment-media--popup)
        (with-temp-buffer
          (should (funcall hidehandler nil)))
        (should-not neoment-media--popup)
        ;; Back in the room, the popup is shown again.
        (neoment-media-test-land 7)
        (should (= (length (neoment-media-test-calls 'show)) 3))))))

;;;; Send permission

(ert-deftest neoment-media-upload-refused-in-read-only-room ()
  (neoment-media-test
    (setf (neoment-room-power-levels room)
          '(:users nil :users-default nil :events nil :events-default 50))
    (with-temp-buffer
      (setq major-mode 'neoment-room-mode
            neoment--room-id "!r:s")
      (let ((asked nil) (uploaded nil) (clipboard nil))
        (cl-letf (((symbol-function 'read-file-name)
                   (lambda (&rest _) (setq asked t) "/tmp/x"))
                  ((symbol-function 'neoment-media--upload-and-compose)
                   (lambda (&rest _) (setq uploaded t)))
                  ((symbol-function 'neoment-media-clipboard-png)
                   (lambda (&rest _) (setq clipboard t) nil)))
          (neoment-room-upload)
          (neoment-room-upload-clipboard-image))
        (should-not asked)
        (should-not clipboard)
        (should-not uploaded)
        (should-not neoment-test--requests)
        (should (equal (length (seq-filter
                                (lambda (m)
                                  (equal m "[Neoment] You do not have permission to post to this room"))
                                neoment-test--messages))
                       2))))))

;;;; Links of a message

(defun neoment-media-test-text-message (id content &rest props)
  "Return the text message ID with CONTENT; PROPS are added."
  (apply #'neoment-message--create :id id :sender "@a:s" :content content
         :timestamp 1000 props))

(defmacro neoment-media-test-on (message word &rest body)
  "Run BODY in a buffer showing MESSAGE, with point on WORD if non-nil."
  (declare (indent 2))
  `(let ((buffer (neoment-media-test-buffer ,message)))
     (unwind-protect
         (progn
           (let ((word ,word))
             (when word
               (search-forward word)
               (goto-char (match-beginning 0))))
           ,@body)
       (kill-buffer buffer))))

(defun neoment-media-test-links (content &optional word &rest props)
  "Return the message links of a message with CONTENT, point on WORD.
PROPS are added to the message."
  (neoment-media-test-on
      (apply #'neoment-media-test-text-message "$m" content props) word
    (neoment-media--message-links)))

(ert-deftest neoment-media-message-links ()
  (neoment-media-test
    (save-window-excursion
      (should-not (neoment-media-test-links "plain"))
      (should (equal (neoment-media-test-links "see [docs](https://example.org) today" "today")
                     '(("https://example.org" . "docs"))))
      ;; On the first line of a two-line message, the link of the second.
      (should (equal (neoment-media-test-links "first line\nsee [docs](https://example.org)"
                                               "first")
                     '(("https://example.org" . "docs"))))
      (should (equal (neoment-media-test-links
                      "[docs](https://example.org) and [https://b.example](https://b.example)"
                      "and")
                     '(("https://example.org" . "docs")
                       ("https://b.example" . "https://b.example"))))
      ;; Each URL once, with the text of its first link.
      (should (equal (neoment-media-test-links
                      "[a](https://a.example) [b](https://b.example) [again](https://a.example)")
                     '(("https://a.example" . "a") ("https://b.example" . "b"))))
      ;; Bare URLs are links too, in order with markdown links.
      (should (equal (neoment-media-test-links
                      "see https://bare.example/x, then [docs](https://example.org)" "see")
                     '(("https://bare.example/x" . "https://bare.example/x")
                       ("https://example.org" . "docs"))))
      ;; Mentions, emoticons and spoilers are left out.
      (let ((links (neoment-media-test-links
                    (concat "[Alice](https://matrix.to/#/@alice:s) look "
                            "[img:party](mxc://s/p) [Spoiler](<https://secret.example>) "
                            "[docs](https://example.org)")
                    "look")))
        (should (equal links '(("https://example.org" . "docs"))))
        (should-not (string-search "secret" (format "%S" links))))
      ;; The links of the reply quote belong to the quoted message.
      (should-not (neoment-media-test-links
                   "my answer" "answer"
                   :replying-to (neoment-media-test-text-message
                                 "$o" "see [docs](https://example.org)"))))))

(ert-deftest neoment-media-choose-link ()
  (neoment-media-test
    (let ((links '(("https://example.org" . "docs")
                   ("https://b.example" . "https://b.example")
                   ("https://c.example" . "")))
          (asked nil))
      (should-not (neoment-media--choose-link nil))
      ;; One link: nothing is asked.
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (&rest _) (error "Asked"))))
        (should (equal (neoment-media--choose-link '(("https://a.example" . "a")))
                       "https://a.example")))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt collection &optional _pred require-match &rest _)
                   (setq asked (list prompt require-match
                                     (all-completions "" collection)
                                     (funcall collection "" nil 'metadata)))
                   "docs — https://example.org")))
        (should (equal (neoment-media--choose-link links) "https://example.org"))
        (should (equal (nth 0 asked) "Open link: "))
        (should (eq (nth 1 asked) t))
        (should (equal (nth 2 asked) '("docs — https://example.org"
                                       "https://b.example"
                                       "https://c.example")))
        (should (eq (alist-get 'display-sort-function (cdr (nth 3 asked))) 'identity))
        (should (eq (alist-get 'cycle-sort-function (cdr (nth 3 asked))) 'identity)))
      ;; A busy minibuffer asks nothing.
      (setq asked nil)
      (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t))
                ((symbol-function 'completing-read)
                 (lambda (&rest _) (setq asked t) "https://b.example")))
        (should-not (neoment-media--choose-link links))
        (should-not asked)
        (should (neoment-test-message-p "Open link cancelled: minibuffer is busy"))))))

(defmacro neoment-media-test-browse (answer &rest body)
  "Run BODY with `browse-url' recording into `browsed'.
`completing-read' records its candidates into `asked' and returns
ANSWER, or signals `quit' when ANSWER is the symbol quit.  Opened
attachments are recorded into `got'."
  (declare (indent 1))
  `(let ((browsed nil) (asked nil) (got nil))
     (let ((neoment-on-open-attachment-function
            (lambda (path att) (push (list path att) got))))
       (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed)))
                 ((symbol-function 'completing-read)
                  (lambda (_prompt collection &rest _)
                    (push (all-completions "" collection) asked)
                    (if (eq ,answer 'quit) (signal 'quit nil) ,answer))))
         ,@body))))

(ert-deftest neoment-media-open-message-link ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-browse "b — https://b.example"
        ;; One link off point: opened without asking.
        (neoment-media-test-on
            (neoment-media-test-text-message "$m" "see [docs](https://example.org) today")
            "today"
          (neoment-room-open-attachment))
        (should (equal browsed '("https://example.org")))
        (should-not asked)
        ;; Two links: the chosen one is opened.
        (setq browsed nil)
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "[a](https://a.example) or [b](https://b.example)")
            "or"
          (neoment-room-open-attachment))
        (should (equal asked '(("a — https://a.example" "b — https://b.example"))))
        (should (equal browsed '("https://b.example")))
        ;; The link at point still wins.
        (setq browsed nil asked nil)
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "[a](https://a.example) or [b](https://b.example)")
            "b]"
          (neoment-room-open-attachment))
        (should-not asked)
        (should (equal browsed '("https://b.example")))
        ;; Only a mention.
        (setq browsed nil)
        (neoment-media-test-on
            (neoment-media-test-text-message "$m" "hi [Alice](https://matrix.to/#/@alice:s)")
            "hi"
          (neoment-room-open-attachment))
        (should (neoment-test-message-p "No link or attachment on this message"))
        (should-not browsed)
        ;; The attachment comes before the caption's link.
        (neoment-media-test-on
            (neoment-message--create
             :id "$f" :sender "@a:s" :timestamp 1000
             :content "see [docs](https://example.org) now"
             :attachment '(:type file :filename "report.pdf" :mxc-url "mxc://s/doc"))
            "now"
          (neoment-room-open-attachment))
        (should-not browsed)
        (should (neoment-media-test-hashed-p (car (car got)) "report" ".pdf")))
      ;; Quitting the prompt opens nothing.
      (neoment-media-test-browse 'quit
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "[a](https://a.example) or [b](https://b.example)")
            "or"
          (should (eq (condition-case nil
                          (progn (neoment-room-open-attachment) 'done)
                        (quit 'quit))
                      'quit)))
        (should asked)
        (should-not browsed)))))

(ert-deftest neoment-media-open-message-link-thread ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-browse nil
        (let ((messages (neoment-room-messages (neoment-get-room "!r:s"))))
          (puthash "$a" (neoment-media-test-text-message "$a" "root" :thread-replies-count 1)
                   messages)
          (puthash "$t" (neoment-media-test-text-message
                         "$t" "see [docs](https://example.org) today"
                         :timestamp 2000 :thread-root-id "$a")
                   messages))
        (let ((buffer (generate-new-buffer "neoment-media-test-thread")))
          (unwind-protect
              (progn
                (neoment-room--setup-buffer buffer "!r:s" "$a")
                (switch-to-buffer buffer)
                (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
                  (neoment-room-render-buffer))
                (goto-char (point-min))
                (search-forward "today")
                (neoment-room-open-attachment))
            (kill-buffer buffer)))
        (should (equal browsed '("https://example.org")))))))

;; Grouped messages of one sender keep their own links.
(ert-deftest neoment-media-open-message-link-same-sender ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-browse nil
        (puthash "$p" (neoment-media-test-text-message "$p" "plain words")
                 (neoment-room-messages (neoment-get-room "!r:s")))
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$k" "see [docs](https://example.org) today" :timestamp 2000)
            nil
          (goto-char (point-min))
          (search-forward "plain")
          (neoment-room-open-attachment)
          (should (neoment-test-message-p "No link or attachment on this message"))
          (should-not browsed)
          (goto-char (point-min))
          (search-forward "today")
          (neoment-room-open-attachment)
          (should (equal browsed '("https://example.org"))))
        (should-not asked)))))

(ert-deftest neoment-media-open-message-link-same-url ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-browse 'quit
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "[a](https://a.example) and [same](https://a.example)")
            "and"
          (neoment-room-open-attachment))
        (should-not asked)
        (should (equal browsed '("https://a.example")))))))

(ert-deftest neoment-media-open-message-link-spoiler ()
  (neoment-media-test
    (save-window-excursion
      (let ((shown nil))
        (neoment-media-test-browse 'quit
          (cl-letf (((symbol-function 'message)
                     (lambda (format-string &rest args)
                       (when format-string
                         (push (apply #'format-message format-string args) shown)))))
            (neoment-media-test-on
                (neoment-media-test-text-message
                 "$m" "[Spoiler](<https://secret.example>) and [docs](https://example.org)")
                "and"
              (neoment-room-open-attachment)))
          (should-not asked)
          (should (equal browsed '("https://example.org")))
          (should-not (seq-some (lambda (m) (string-search "secret.example" m))
                                (append shown neoment-test--messages))))))))

(ert-deftest neoment-media-open-with-message-link ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-browse "b — https://b.example"
        (neoment-media-test-open-with "mpv"
          ;; A link at point, even on a message with an attachment.
          (neoment-media-test-on
              (neoment-media-test-text-message
               "$m" "see [docs](https://example.org)"
               :attachment '(:type file :filename "f.pdf" :mxc-url "mxc://s/f"))
              "docs"
            (neoment-room-open-attachment-with))
          (should-not (neoment-test-message-p "No file to open here"))
          (should-not (neoment-test-message-p "Fetching attachment f.pdf..."))
          (should (equal neoment-media-test--prompts
                         '(("Open https://example.org with: " ("https://example.org")))))
          (should (equal (car (car neoment-media-test--runs)) "mpv"))
          (should (equal (cadr (car neoment-media-test--runs)) '("https://example.org")))
          (should (equal (file-name-as-directory (caddr (car neoment-media-test--runs)))
                         (file-name-as-directory (neoment-storage-media-dir))))
          ;; A link chosen from the message.
          (neoment-media-test-on
              (neoment-media-test-text-message
               "$m" "[a](https://a.example) or [b](https://b.example)")
              "or"
            (neoment-room-open-attachment-with))
          (should (equal (car asked) '("a — https://a.example" "b — https://b.example")))
          (should (equal (car (car neoment-media-test--prompts))
                         "Open https://b.example with: "))
          (should (equal (cadr (car neoment-media-test--runs)) '("https://b.example")))
          ;; The attachment comes before the caption's link.
          (neoment-media-test-on
              (neoment-message--create
               :id "$f" :sender "@a:s" :timestamp 1000
               :content "see [docs](https://example.org) now"
               :attachment '(:type file :filename "report.pdf" :mxc-url "mxc://s/doc"))
              "now"
            (neoment-room-open-attachment-with))
          (should (equal (car (car neoment-media-test--prompts)) "Open report.pdf with: "))
          (should (neoment-media-test-hashed-p (car (cadr (car neoment-media-test--runs)))
                                               "report" ".pdf"))
          (should-not browsed)
          (should-not got)
          (should (= 1 (seq-count (lambda (r) (eq (plist-get r :as) 'file))
                                  neoment-test--requests))))))))

;; Only `shell-command' is stubbed, so Dired quotes the URL for real.
(ert-deftest neoment-media-open-url-with-shell-command-line ()
  (neoment-media-test
    (let ((url "https://example.org/watch?v=1&t=2;x")
          (shell-commands nil))
      (require 'dired-aux)
      (cl-letf (((symbol-function 'dired-guess-shell-command)
                 (lambda (_prompt _files) "firefox"))
                ((symbol-function 'shell-command)
                 (lambda (command &rest _) (push command shell-commands))))
        (neoment-media--open-url-with url))
      (should (= (length shell-commands) 1))
      (should (string-prefix-p (concat "firefox " (shell-quote-argument url))
                               (car shell-commands)))
      (should (neoment-test-message-p "Opening URL...")))))

;;;; URL previews (issue #317)

(defvar neoment-media-test--previews nil
  "Alist of URL -> result answered to preview requests; others stay pending.")

(defvar neoment-media-test--encryption 'pending
  "Result answered to `m.room.encryption' state requests.")

(defmacro neoment-media-test-preview (&rest body)
  "Run BODY as `neoment-media-test', with fresh URL preview state.
The room `room' is unencrypted.  Preview requests are answered from
`neoment-media-test--previews' and encryption requests with
`neoment-media-test--encryption'."
  (declare (indent 0))
  `(neoment-media-test
     (let ((neoment-media--url-previews (make-hash-table :test 'equal))
           (neoment-media--url-preview-requests (make-hash-table :test 'equal))
           (neoment-api--encryption-requests (make-hash-table :test 'equal))
           (neoment-media--encryption-failures (make-hash-table :test 'equal))
           (neoment-media--url-previews-unsupported nil)
           (neoment-media--popup nil)
           (neoment-url-previews nil)
           (neoment-url-previews-in-encrypted-rooms nil)
           (neoment-url-preview-max-per-message 1)
           (neoment-url-preview-description-lines 2)
           (neoment-media-test--previews nil)
           (neoment-media-test--encryption 'pending)
           (fallback neoment-media-test--http))
       (setq neoment-media-test--http
             (lambda (args)
               (let ((url (plist-get args :url)))
                 (cond
                  ((string-search "/preview_url" url)
                   (or (cdr (assoc (alist-get 'url (plist-get args :query))
                                   neoment-media-test--previews))
                       'pending))
                  ((string-search "m.room.encryption" url)
                   neoment-media-test--encryption)
                  (t (funcall fallback args))))))
       (save-window-excursion
         (unwind-protect (progn ,@body)
           (dolist (buffer (buffer-list))
             (let ((timer (buffer-local-value 'neoment-media--url-preview-timer buffer)))
               (when (timerp timer) (cancel-timer timer)))))))))

(defun neoment-media-test-preview-requests ()
  "Return the URLs sent for preview, oldest first."
  (delq nil (mapcar (lambda (r)
                      (and (string-search "/preview_url" (plist-get r :url))
                           (alist-get 'url (plist-get r :query))))
                    neoment-test--requests)))

(defun neoment-media-test-preview-request-list ()
  "Return the preview requests sent, oldest first."
  (seq-filter (lambda (r) (string-search "/preview_url" (plist-get r :url)))
              neoment-test--requests))

(defun neoment-media-test-preview-request ()
  "Return the first preview request sent."
  (car (neoment-media-test-preview-request-list)))

(defun neoment-media-test-encryption-requests ()
  "Return the encryption state requests sent."
  (seq-filter (lambda (r) (string-search "m.room.encryption" (plist-get r :url)))
              neoment-test--requests))

(defun neoment-media-test-ts-message (id content &rest props)
  "Return the text message ID with CONTENT; PROPS are set, :timestamp too."
  (let ((message (neoment-media-test-text-message id content)))
    (cl-loop for (key value) on props by #'cddr
             do (setf (cl-struct-slot-value 'neoment-message
                                            (intern (substring (symbol-name key) 1))
                                            message)
                      value))
    message))

(defconst neoment-media-test-example
  '(:ok ((og:title . "Example") (og:description . "An example page.")
         (og:site_name . "Example Inc")))
  "A preview answer for https://example.org.")

(defun neoment-media-test-collect (url &optional ts force)
  "Request the preview of URL at TS and return the list of results it got."
  (let ((got nil))
    (neoment-media-url-preview url (or ts 1000) (lambda (r) (push r got)) force)
    got))

;;;;; Encryption fetch

(ert-deftest neoment-media-encryption-fetch-found ()
  (neoment-media-test-preview
    (setf (neoment-room-encryption room) nil
          neoment-media-test--encryption '(:ok ((algorithm . "m.megolm.v1.aes-sha2"))))
    (let ((got 'none))
      (neoment-api-with-room-encryption room (lambda (v) (setq got v)))
      (should (eq got 'encrypted))
      (should (eq (neoment-room-encryption room) 'encrypted))
      (should (string-suffix-p "/rooms/%21r%3As/state/m.room.encryption/"
                               (plist-get (car (neoment-media-test-encryption-requests))
                                          :url)))
      ;; Known now: no new request.
      (neoment-api-with-room-encryption room #'ignore)
      (should (= (length (neoment-media-test-encryption-requests)) 1)))))

(ert-deftest neoment-media-encryption-fetch-not-found ()
  (neoment-media-test-preview
    (setf (neoment-room-encryption room) nil
          neoment-media-test--encryption
          '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Event not found")))
    (let ((got 'none))
      (neoment-api-with-room-encryption room (lambda (v) (setq got v)))
      (should (eq got 'unencrypted))
      (should (eq (neoment-room-encryption room) 'unencrypted)))))

(ert-deftest neoment-media-encryption-fetch-failure ()
  (neoment-media-test-preview
    (dolist (err '((:status 500 :errcode "M_UNKNOWN") (:status nil :error "Network error")
                   (:status 404 :errcode nil)))
      (setf (neoment-room-encryption room) nil
            neoment-media-test--encryption (list :error err))
      (let ((got 'none))
        (neoment-api-with-room-encryption room (lambda (v) (setq got v)))
        (should-not got)
        (should-not (neoment-room-encryption room))))
    ;; A failure is not remembered: the next caller fetches again.
    (should (= (length (neoment-media-test-encryption-requests)) 3))))

(ert-deftest neoment-media-encryption-fetch-merged ()
  (neoment-media-test-preview
    (setf (neoment-room-encryption room) nil)
    (let ((got nil))
      (neoment-api-with-room-encryption room (lambda (v) (push (cons 1 v) got)))
      (neoment-api-with-room-encryption room (lambda (v) (push (cons 2 v) got)))
      (should (= (length (neoment-media-test-encryption-requests)) 1))
      (funcall (plist-get (car (neoment-media-test-encryption-requests)) :callback)
               '(:error (:status 404 :errcode "M_NOT_FOUND")))
      (should (equal (reverse got) '((1 . unencrypted) (2 . unencrypted)))))))

(ert-deftest neoment-media-encryption-late-404-after-sync ()
  (neoment-media-test-preview
    (setf (neoment-room-encryption room) nil)
    (let ((got 'none))
      (neoment-api-with-room-encryption room (lambda (v) (setq got v)))
      ;; A sync makes the room encrypted while the fetch is in flight.
      (neoment-events-handle
       room (neoment-test-event "m.room.encryption" :state-key ""
                                :content '((algorithm . "m.megolm.v1.aes-sha2"))))
      (funcall (plist-get (car (neoment-media-test-encryption-requests)) :callback)
               '(:error (:status 404 :errcode "M_NOT_FOUND")))
      (should (eq got 'encrypted))
      (should (eq (neoment-room-encryption room) 'encrypted)))))

(ert-deftest neoment-media-encryption-fetch-forgotten-on-reset ()
  (neoment-media-test-preview
    (setf (neoment-room-encryption room) nil)
    (let ((got 'none))
      (neoment-api-with-room-encryption room (lambda (v) (setq got v)))
      (let ((callback (plist-get (car (neoment-media-test-encryption-requests)) :callback)))
        (neoment-api--forget-encryption-fetches)
        (should (zerop (hash-table-count neoment-api--encryption-requests)))
        ;; A late answer is dropped.
        (funcall callback '(:error (:status 404 :errcode "M_NOT_FOUND")))
        (should (eq got 'none))
        (should-not (neoment-room-encryption room))))))

;;;;; Previewable URLs and parsing

(ert-deftest neoment-media-url-previewable ()
  (dolist (url '("https://example.org" "http://example.org/a?b=c#d"
                 "HTTPS://Example.org/x" "https://matrix.org/blog"))
    (should (neoment-media-url-previewable-p url)))
  (dolist (url '("ftp://files.example/x" "mxc://s/abc" "https://matrix.to/#/#dev:s"
                 "https://matrix.to/#/!room:s/$event?via=s"
                 "https://matrix.to/#/@alice:s" "https://MATRIX.TO/#/@alice:s"
                 "mailto:a@example.org" "https:///nohost" "example.org" "" nil 42))
    (should-not (neoment-media-url-previewable-p url))))

(ert-deftest neoment-media-url-preview-parse ()
  (should (equal (neoment-media--parse-url-preview nil)
                 '(:title nil :description nil :site nil :image nil)))
  (should (equal (neoment-media--parse-url-preview
                  '((og:title . "Tom &amp; Jerry&#39;s") (og:description . "a &lt;b&gt; &quot;c&quot; &#x263A; &bogus; &#0;")
                    (og:site_name . "  Site\n\n  Name ") (og:image . "mxc://s/i")
                    (og:url . "https://x")))
                 '(:title "Tom & Jerry's" :description "a <b> \"c\" ☺ &bogus; &#0;"
                          :site "Site Name" :image "mxc://s/i")))
  ;; Multi-line values and non-breaking spaces collapse; blank values are nil.
  (should (equal (neoment-media--parse-url-preview
                  '((og:title . "One\n\ttwo&nbsp;&nbsp;three") (og:description . "  \n ")
                    (og:site_name . 5)))
                 '(:title "One two three" :description nil :site nil :image nil))))

;;;;; Fetch and cache

(ert-deftest neoment-media-url-preview-request ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org/a" . ,neoment-media-test-example)))
    (let ((got (neoment-media-test-collect "https://example.org/a" 1700000000000)))
      (should (equal got '((:ok (:title "Example" :description "An example page."
                                       :site "Example Inc" :image nil))))))
    (let ((request (neoment-media-test-preview-request)))
      (should (equal (plist-get request :url)
                     "https://hs.example/_matrix/client/v1/media/preview_url"))
      (should (eq (plist-get request :method) 'get))
      (should (equal (plist-get request :query)
                     '((url . "https://example.org/a") (ts . "1700000000000"))))
      (should (equal (alist-get "Authorization" (plist-get request :headers) nil nil #'equal)
                     "Bearer TOKEN")))))

(ert-deftest neoment-media-url-preview-cached ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews '(("https://example.org" . (:ok nil))))
    (should (equal (neoment-media-test-collect "https://example.org")
                   '((:ok (:title nil :description nil :site nil :image nil)))))
    (should (equal (neoment-media-test-collect "https://example.org" 5 t)
                   '((:ok (:title nil :description nil :site nil :image nil)))))
    (should (equal (neoment-media-test-preview-requests) '("https://example.org")))))

(ert-deftest neoment-media-url-preview-merged ()
  (neoment-media-test-preview
    (let ((got nil))
      (neoment-media-url-preview "https://example.org" 1 (lambda (r) (push (cons 1 r) got)))
      (neoment-media-url-preview "https://example.org" 1 (lambda (r) (push (cons 2 r) got)))
      (should (equal (neoment-media-test-preview-requests) '("https://example.org")))
      (funcall (plist-get (neoment-media-test-preview-request) :callback) neoment-media-test-example)
      (should (equal (mapcar #'car (reverse got)) '(1 2)))
      (should (equal (cdr (nth 0 got)) (cdr (nth 1 got)))))))

(ert-deftest neoment-media-url-preview-permanent-failure ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews
          '(("https://intranet.example" . (:error (:status 403 :errcode "M_FORBIDDEN")))))
    (should (equal (neoment-media-test-collect "https://intranet.example")
                   '((:error (:status 403 :errcode "M_FORBIDDEN")))))
    (neoment-media-test-collect "https://intranet.example")
    (neoment-media-test-collect "https://intranet.example" 1 t)
    (should (equal (neoment-media-test-preview-requests) '("https://intranet.example")))))

(ert-deftest neoment-media-url-preview-transient-failure ()
  (neoment-media-test-preview
    (dolist (err '((:status nil :error "Network error")
                   (:status 429 :errcode "M_LIMIT_EXCEEDED")
                   (:status 502 :errcode "M_UNKNOWN")))
      (clrhash neoment-media--url-previews)
      (setq neoment-test--requests nil
            neoment-media-test--previews `(("https://example.org" . (:error ,err))))
      (should (equal (neoment-media-test-collect "https://example.org")
                     `((:error ,err))))
      ;; Without FORCE the cached failure is returned; with it, a new request.
      (should (equal (neoment-media-test-collect "https://example.org") `((:error ,err))))
      (should (= (length (neoment-media-test-preview-requests)) 1))
      (neoment-media-test-collect "https://example.org" 1 t)
      (should (= (length (neoment-media-test-preview-requests)) 2)))))

(ert-deftest neoment-media-url-preview-unsupported ()
  (dolist (err '((:status 404 :errcode "M_UNRECOGNIZED") (:status 400 :errcode "M_UNRECOGNIZED")
                 (:status 404) (:status 405)))
    (neoment-media-test-preview
      (setq neoment-media-test--previews `(("https://example.org" . (:error ,err))))
      (should (equal (neoment-media-test-collect "https://example.org") '((:unsupported))))
      (should neoment-media--url-previews-unsupported)
      (should (equal (neoment-media-test-collect "https://other.example" 1 t)
                     '((:unsupported))))
      (should (equal (neoment-media-test-preview-requests) '("https://example.org")))))
  ;; A 404 naming the URL is a failure of that URL only.
  (neoment-media-test-preview
    (setq neoment-media-test--previews
          '(("https://example.org" . (:error (:status 404 :errcode "M_NOT_FOUND")))))
    (neoment-media-test-collect "https://example.org")
    (should-not neoment-media--url-previews-unsupported)))

(ert-deftest neoment-media-url-preview-refused-url-never-sent ()
  (neoment-media-test-preview
    (dolist (url '("ftp://files.example/x" "https://matrix.to/#/#dev:s" "mxc://s/x"))
      (should (eq (car (car (neoment-media-test-collect url 1 t))) :error)))
    (should-not (neoment-media-test-preview-requests))))

(ert-deftest neoment-media-url-preview-reset ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-collect "https://example.org")
    (setq neoment-media--url-previews-unsupported nil)
    (run-hooks 'neoment-client-reset-hook)
    (neoment-test-new-client)
    (neoment-media-test-collect "https://example.org")
    (should (= (length (neoment-media-test-preview-requests)) 2))
    ;; Quitting forgets them too.
    (setq neoment-media--url-previews-unsupported t)
    (run-hooks 'neoment-http-shutdown-hook)
    (should (zerop (hash-table-count neoment-media--url-previews)))
    (should-not neoment-media--url-previews-unsupported)))

(ert-deftest neoment-media-url-preview-late-answer-after-reset ()
  (neoment-media-test-preview
    (let ((got nil))
      (neoment-media-url-preview "https://example.org" 1 (lambda (r) (push r got)))
      (let ((callback (plist-get (neoment-media-test-preview-request) :callback)))
        (neoment-media--forget-url-previews)
        (funcall callback neoment-media-test-example)
        (should-not got)
        (should (zerop (hash-table-count neoment-media--url-previews)))
        (should (zerop (hash-table-count neoment-media--url-preview-requests)))))))

(ert-deftest neoment-media-url-preview-never-saved ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org/secret" . ,neoment-media-test-example)))
    (neoment-media-test-collect "https://example.org/secret")
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-storage-save-session)
    (dolist (file (directory-files-recursively user-emacs-directory ""))
      (with-temp-buffer
        (insert-file-contents file)
        (should-not (string-search "example.org/secret" (buffer-string)))
        (should-not (string-search "An example page" (buffer-string)))))))

;;;;; Shared link candidates

(ert-deftest neoment-media-choose-link-custom-prompt ()
  (neoment-media-test
    (let ((asked nil))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt &rest _) (setq asked prompt) "https://b.example")))
        (should (equal (neoment-media--choose-link
                        '(("https://a.example" . "") ("https://b.example" . ""))
                        "Preview link: ")
                       "https://b.example"))
        (should (equal asked "Preview link: ")))
      (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t)))
        (should-not (neoment-media--choose-link
                     '(("https://a.example" . "") ("https://b.example" . ""))
                     "Preview link: " "Preview link cancelled: minibuffer is busy"))
        (should (neoment-test-message-p "Preview link cancelled: minibuffer is busy"))))))

;;;;; Options

(ert-deftest neoment-url-preview-option-defaults ()
  (dolist (pair '((neoment-url-previews . nil)
                  (neoment-url-previews-in-encrypted-rooms . nil)
                  (neoment-url-preview-max-per-message . 1)
                  (neoment-url-preview-description-lines . 2)))
    (should (custom-variable-p (car pair)))
    (should (equal (eval (car (get (car pair) 'standard-value)) t) (cdr pair)))
    (should (eq (custom-variable-p (car pair)) (custom-variable-p (car pair)))))
  (should (member '(neoment-url-previews custom-variable)
                  (get 'neoment 'custom-group)))
  (should (facep 'neoment-url-preview)))

;;;;; Preview link command

(defvar neoment-media-test--gui nil
  "Non-nil makes `neoment-media-test-preview-command' frames graphical.")

(defmacro neoment-media-test-preview-command (&rest body)
  "Run BODY with `posframe-show' recorded into `shown' and messages into `echoed'.
The frame is graphical when `neoment-media-test--gui' is non-nil.
`completing-read' records (PROMPT . CANDIDATES) into `asked' and picks
the first candidate."
  (declare (indent 0))
  `(let ((shown nil) (echoed nil) (asked nil)
         (had-posframe (featurep 'posframe)))
     (unless had-posframe (provide 'posframe))
     (unwind-protect
         (cl-letf (((symbol-function 'display-graphic-p)
                    (lambda (&rest _) neoment-media-test--gui))
                   ((symbol-function 'posframe-show)
                    (lambda (_buffer &rest args) (push args shown)))
                   ((symbol-function 'posframe-hide) #'ignore)
                   ((symbol-function 'completing-read)
                    (lambda (prompt collection &rest _)
                      (push (cons prompt (all-completions "" collection)) asked)
                      (car (all-completions "" collection))))
                   ((symbol-function 'message)
                    (lambda (fmt &rest args)
                      (when fmt (push (apply #'format fmt args) echoed)))))
           ,@body)
       (unless had-posframe (setq features (delq 'posframe features))))))

(ert-deftest neoment-media-preview-link-on-link ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-preview-command
      (neoment-media-test-on
          (neoment-media-test-ts-message
           "$m" "[docs](https://example.org) and https://b.example" :timestamp 1700000000000)
          "docs"
        (neoment-room-preview-link))
      (should-not asked)
      (should (equal (neoment-media-test-preview-requests) '("https://example.org")))
      (should (equal (alist-get 'ts (plist-get (neoment-media-test-preview-request) :query))
                     "1700000000000"))
      ;; Terminal frame: the echo area.
      (should (member "Example\nAn example page.\nExample Inc — https://example.org"
                      echoed))
      (should-not shown))))

(ert-deftest neoment-media-preview-link-one-link-elsewhere ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-preview-command
      (neoment-media-test-on
          (neoment-media-test-ts-message
           "$m" "see https://matrix.to/#/#dev:s and https://example.org today")
          "today"
        (beginning-of-line)
        (neoment-room-preview-link))
      (should-not asked)
      (should (equal (neoment-media-test-preview-requests) '("https://example.org"))))))

(ert-deftest neoment-media-preview-link-several-links ()
  (neoment-media-test-preview
    (neoment-media-test-preview-command
      (neoment-media-test-on
          (neoment-media-test-ts-message "$m" "[a](https://a.example) and https://b.example")
          "and"
        (neoment-room-preview-link))
      (should (equal asked '(("Preview link: " "a — https://a.example" "https://b.example"))))
      (should (equal (neoment-media-test-preview-requests) '("https://a.example")))
      ;; Pending: the fetch is announced.
      (should (neoment-test-message-p "Fetching preview...")))))

(ert-deftest neoment-media-preview-link-no-link ()
  (neoment-media-test-preview
    (neoment-media-test-preview-command
      (dolist (content '("plain" "only ftp://files.example/x" "hi [Alice](https://matrix.to/#/@alice:s)"))
        (neoment-media-test-on (neoment-media-test-ts-message "$m" content) nil
          (neoment-room-preview-link)))
      (should (= 3 (cl-count "[Neoment] No link on this message" neoment-test--messages
                             :test #'equal)))
      (should-not (neoment-media-test-preview-requests)))))

(ert-deftest neoment-media-preview-link-minibuffer-busy ()
  (neoment-media-test-preview
    (neoment-media-test-preview-command
      (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t)))
        (neoment-media-test-on
            (neoment-media-test-ts-message "$m" "[a](https://a.example) and https://b.example")
            "and"
          (neoment-room-preview-link)))
      (should-not asked)
      (should-not (neoment-media-test-preview-requests)))))

(ert-deftest neoment-media-preview-link-encrypted-room ()
  (neoment-media-test-preview
    (setf (neoment-room-encryption room) 'encrypted)
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-preview-command
      (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") "see"
        (neoment-room-preview-link))
      (should (neoment-test-message-p "URL previews are disabled in encrypted rooms"))
      (should-not (neoment-media-test-preview-requests))
      ;; Allowed by the option.
      (let ((neoment-url-previews-in-encrypted-rooms t))
        (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") "see"
          (neoment-room-preview-link)))
      (should (equal (neoment-media-test-preview-requests) '("https://example.org"))))))

(ert-deftest neoment-media-preview-link-unknown-encryption ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-preview-command
      ;; Unknown, then 404: previewed.
      (setf (neoment-room-encryption room) nil
            neoment-media-test--encryption '(:error (:status 404 :errcode "M_NOT_FOUND")))
      (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") "see"
        (neoment-room-preview-link))
      (should (= (length (neoment-media-test-encryption-requests)) 1))
      (should (equal (neoment-media-test-preview-requests) '("https://example.org")))
      (should (eq (neoment-room-encryption room) 'unencrypted))
      ;; Unknown, then 500: refused and still unknown.
      (setq neoment-test--requests nil)
      (clrhash neoment-media--url-previews)
      (setf (neoment-room-encryption room) nil
            neoment-media-test--encryption '(:error (:status 500 :errcode "M_UNKNOWN")))
      (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") "see"
        (neoment-room-preview-link))
      (should (= (length (neoment-media-test-encryption-requests)) 1))
      (should-not (neoment-media-test-preview-requests))
      (should-not (neoment-room-encryption room))
      (should (neoment-test-message-p "Could not check whether the room is encrypted"))
      (should-not (neoment-test-message-p "URL previews are disabled in encrypted rooms")))))

(ert-deftest neoment-media-preview-link-unsupported-and-errors ()
  (neoment-media-test-preview
    (neoment-media-test-preview-command
      (setq neoment-media-test--previews
            '(("https://a.example" . (:ok nil))
              ("https://b.example" . (:error (:status 502 :errcode "M_UNKNOWN")))
              ("https://c.example" . (:error (:status 404 :errcode "M_UNRECOGNIZED")))))
      (dolist (url '("https://a.example" "https://b.example" "https://c.example"
                     "https://d.example"))
        (neoment-media-test-on (neoment-media-test-ts-message "$m" (concat "see " url)) "see"
          (let ((start (point)))
            (neoment-room-preview-link)
            (should (= (point) start)))))
      (should (neoment-test-message-p "No preview available for https://a.example"))
      (should (neoment-test-message-p "Failed to preview https://b.example: M_UNKNOWN"))
      (should (= 2 (cl-count "[Neoment] URL previews are not available on this homeserver"
                             neoment-test--messages :test #'equal)))
      (should (equal (neoment-media-test-preview-requests)
                     '("https://a.example" "https://b.example" "https://c.example"))))))

(ert-deftest neoment-media-preview-link-popup ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (let ((neoment-media-test--gui t))
      (neoment-media-test-preview-command
        (neoment-media-test-on
            (neoment-media-test-ts-message "$m" "see https://example.org\nsecond line")
            "see"
          (neoment-room-preview-link)
          (should (= (length shown) 1))
          (let ((text (plist-get (car shown) :string)))
            (should (equal (substring-no-properties text)
                           "Example\nAn example page.\nExample Inc — https://example.org"))
            (should (eq (get-text-property 0 'face text) 'bold)))
          (should (equal (nth 2 neoment-media--popup) '(:url-preview "$m" nil)))
          ;; Moving within the message keeps it.
          (forward-line 1)
          (neoment-media--post-command)
          (should neoment-media--popup)
          ;; Leaving the message hides it.
          (goto-char (point-min))
          (neoment-media--post-command)
          (should-not neoment-media--popup)
          ;; So does leaving the buffer.
          (search-forward "see")
          (setq shown nil)
          (neoment-room-preview-link)
          (should shown)
          (with-temp-buffer
            (neoment-media--post-command))
          (should-not neoment-media--popup))))))

(ert-deftest neoment-media-preview-link-late-result ()
  (neoment-media-test-preview
    (let ((neoment-media-test--gui t))
      (neoment-media-test-preview-command
        (let ((messages (neoment-room-messages room)))
          (puthash "$n" (neoment-media-test-ts-message "$n" "next" :timestamp 2000) messages))
        (neoment-media-test-on
            (neoment-media-test-ts-message "$m" "see https://example.org")
            "see"
          (neoment-room-preview-link)
          (neoment-room-next-message)
          (let ((after (point)))
            (setq echoed nil)
            (funcall (plist-get (neoment-media-test-preview-request) :callback)
                     neoment-media-test-example)
            (should (= (point) after))
            (should-not shown)
            (should-not echoed)
            (should-not neoment-media--popup)))
        ;; An error after leaving is dropped too.
        (setq neoment-test--messages nil)
        (clrhash neoment-media--url-previews)
        (neoment-media-test-on
            (neoment-media-test-ts-message "$m" "see https://example.org")
            "see"
          (neoment-room-preview-link)
          (neoment-room-next-message)
          (funcall (plist-get (car (last (neoment-media-test-preview-request-list))) :callback)
                   '(:error (:status 502 :errcode "M_UNKNOWN")))
          (should-not (seq-find (lambda (m) (string-search "Failed" m))
                                neoment-test--messages)))))))

(ert-deftest neoment-media-preview-link-key-and-menu ()
  (should (eq (keymap-lookup neoment-room-mode-map "b") 'neoment-room-preview-link))
  (should (commandp 'neoment-room-preview-link))
  (let ((suffix (transient-get-suffix 'neoment-room-menu "b")))
    (should suffix)
    (should (eq (cadr (memq :command (flatten-tree suffix))) 'neoment-room-preview-link))
    (should (member "Preview link" (flatten-tree suffix)))))

;;;;; Automatic preview blocks

(defun neoment-media-test-cache (url &rest preview)
  "Cache PREVIEW (a plist) as the preview of URL."
  (puthash url (list :ok preview) neoment-media--url-previews))

(defun neoment-media-test-block-lines ()
  "Return the text of the preview block lines of the current buffer."
  (let ((lines nil))
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (when (get-text-property (point) 'neoment-url-preview)
          (push (buffer-substring-no-properties (point) (line-end-position)) lines))
        (forward-line 1)))
    (nreverse lines)))

(ert-deftest neoment-media-url-preview-block ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (neoment-media-test-cache "https://example.org" :title "Example"
                              :description (concat "Line one of the description is long enough to be "
                                                   "filled over several lines, and then it goes on "
                                                   "for a while longer so that it needs a third line "
                                                   "and even a fourth line to fit all of it in."))
    (neoment-media-test-on
        (neoment-media-test-ts-message "$m" "see https://example.org today"
                                         :reactions '(("👍" ("$r" . "@b:s"))))
        "today"
      (let ((lines (neoment-media-test-block-lines)))
        (should (= (length lines) 3))
        (should (equal (nth 0 lines) "▎ Example"))
        (should (string-prefix-p "▎ Line one" (nth 1 lines)))
        (should (string-suffix-p "…" (nth 2 lines))))
      (goto-char (point-min))
      (search-forward "▎ ")
      (should (memq 'bold (ensure-list (get-text-property (point) 'face))))
      (should (get-text-property (point) 'neoment-decoration))
      (should (equal (get-text-property (point) 'neoment-message) "$m"))
      (should-not (get-text-property (point) 'neoment-link))
      ;; The block comes before the reactions.
      (should (< (point) (save-excursion (search-forward "👍"))))
      ;; `r' from the block replies to its message.
      (should (equal (neoment-message-id (neoment-room-message-at-point)) "$m"))
      ;; Copying the message leaves the block out.
      (let ((copied (filter-buffer-substring (point-min) (point-max))))
        (should (string-search "today" copied))
        (should-not (string-search "Example" copied))))))

(ert-deftest neoment-media-url-preview-block-reply-from-block ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (neoment-media-test-cache "https://example.org" :title "Example")
    (let ((replied nil))
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (_room-id &rest args)
                   (setq replied (plist-get (plist-get args :relation) :message)))))
        (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org")
            "▎ "
          (neoment-room-reply)))
      (should replied)
      (should (equal (neoment-message-id replied) "$m")))))

(ert-deftest neoment-media-url-preview-block-not-shown ()
  (neoment-media-test-preview
    (neoment-media-test-cache "https://example.org" :title "Example" :description "Text")
    (neoment-media-test-cache "https://empty.example")
    ;; Option off.
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (should-not (neoment-media-test-block-lines)))
    (setq neoment-url-previews t)
    ;; Empty preview.
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://empty.example") nil
      (should-not (neoment-media-test-block-lines)))
    ;; Quoted link.
    (neoment-media-test-on
        (neoment-media-test-ts-message
         "$m" "my answer"
         :replying-to (neoment-media-test-ts-message "$o" "see https://example.org"))
        nil
      (should-not (neoment-media-test-block-lines)))
    ;; Redacted message.
    (neoment-media-test-on
        (neoment-media-test-ts-message "$m" "see https://example.org" :was-redacted t) nil
      (should-not (neoment-media-test-block-lines)))
    ;; Encrypted or unknown room.
    (dolist (encryption '(encrypted nil))
      (setf (neoment-room-encryption room) encryption)
      (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
        (should-not (neoment-media-test-block-lines))))
    (let ((neoment-url-previews-in-encrypted-rooms t))
      (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
        (should (neoment-media-test-block-lines))))))

(ert-deftest neoment-media-url-preview-block-first-links-only ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (neoment-media-test-cache "https://a.example" :title "A")
    (neoment-media-test-cache "https://b.example" :title "B")
    (neoment-media-test-on
        (neoment-media-test-ts-message
         "$m" "https://matrix.to/#/#dev:s https://a.example https://b.example")
        nil
      (should (equal (neoment-media-test-block-lines) '("▎ A"))))
    (let ((neoment-url-preview-max-per-message 2)
          (neoment-url-preview-description-lines 0))
      (neoment-media-test-cache "https://a.example" :title "A" :description "Hidden")
      (neoment-media-test-on
          (neoment-media-test-ts-message "$m" "https://a.example https://b.example")
          nil
        (should (equal (neoment-media-test-block-lines) '("▎ A" "▎ B")))))))

(ert-deftest neoment-media-url-preview-block-keeps-point ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (neoment-media-test-on
        (neoment-media-test-ts-message "$m" "see https://example.org"
                                         :reactions '(("👍" ("$r" . "@b:s"))))
        "👍"
      (forward-char 1)
      (let ((column (current-column))
            (start (window-start)))
        (neoment-media-test-cache "https://example.org" :title "Example"
                                  :description "An example page.")
        (neoment-room-render-buffer)
        (should (neoment-media-test-block-lines))
        (should (equal (buffer-substring-no-properties (line-beginning-position)
                                                       (line-end-position))
                       (save-excursion
                         (goto-char (point-min))
                         (search-forward "👍")
                         (buffer-substring-no-properties (line-beginning-position)
                                                         (line-end-position)))))
        (should (= (current-column) column))
        (should (= (window-start) start))))))

(ert-deftest neoment-media-url-preview-block-keeps-window-start ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (let ((messages (neoment-room-messages room)))
      (dotimes (i 40)
        (puthash (format "$f%02d" i)
                 (neoment-media-test-ts-message (format "$f%02d" i) (format "filler %02d" i)
                                                  :timestamp (+ 10 i))
                 messages)))
    (neoment-media-test-on
        (neoment-media-test-ts-message "$m" "see https://example.org" :timestamp 5)
        nil
      ;; The link message is at the top; start the window below it.
      (goto-char (point-min))
      (search-forward "filler 10")
      (set-window-start (selected-window) (line-beginning-position))
      (search-forward "filler 15")
      (let ((start-text (save-excursion
                          (goto-char (window-start))
                          (buffer-substring-no-properties (point) (line-end-position))))
            (point-text (buffer-substring-no-properties (line-beginning-position)
                                                        (line-end-position))))
        (neoment-media-test-cache "https://example.org" :title "Example")
        (neoment-room-render-buffer)
        (should (neoment-media-test-block-lines))
        (should (equal (save-excursion
                         (goto-char (window-start))
                         (buffer-substring-no-properties (point) (line-end-position)))
                       start-text))
        (should (equal (buffer-substring-no-properties (line-beginning-position)
                                                       (line-end-position))
                       point-text))))))

;;;;; Automatic requests

(ert-deftest neoment-media-auto-previews-option-off ()
  (neoment-media-test-preview
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (should-not neoment-media--url-preview-timer)
      (neoment-media--request-url-previews (current-buffer)))
    (should-not (neoment-media-test-preview-requests))))

(ert-deftest neoment-media-auto-previews-visible-message ()
  (neoment-media-test-preview
    (setq neoment-url-previews t
          neoment-media-test--previews `(("https://a.example" . ,neoment-media-test-example)))
    (let ((refreshed nil))
      (cl-letf (((symbol-function 'neoment-room-refresh)
                 (lambda (room-id) (push room-id refreshed))))
        (neoment-media-test-on
            (neoment-media-test-ts-message "$m" "https://a.example and https://b.example"
                                             :timestamp 1700000000000)
            nil
          (should (timerp neoment-media--url-preview-timer))
          (neoment-media--request-url-previews (current-buffer))))
      (should (equal (neoment-media-test-preview-requests) '("https://a.example")))
      (should (equal (alist-get 'ts (plist-get (neoment-media-test-preview-request) :query))
                     "1700000000000"))
      (should (equal refreshed '("!r:s"))))))

(ert-deftest neoment-media-auto-previews-far-messages ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (let ((messages (neoment-room-messages room)))
      (puthash "$old" (neoment-media-test-ts-message "$old" "see https://old.example"
                                                       :timestamp 1)
               messages)
      (dotimes (i 120)
        (puthash (format "$f%03d" i)
                 (neoment-media-test-ts-message (format "$f%03d" i) (format "filler %03d" i)
                                                  :timestamp (+ 10 i))
                 messages)))
    (neoment-media-test-on
        (neoment-media-test-ts-message "$m" "see https://new.example" :timestamp 1000)
        nil
      (goto-char (point-max))
      (recenter -1)
      (redisplay)
      (neoment-media--request-url-previews (current-buffer))
      (should (equal (neoment-media-test-preview-requests) '("https://new.example")))
      ;; Scrolling to the top reaches the old message.
      (goto-char (point-min))
      (set-window-start (selected-window) (point-min))
      (neoment-media--request-url-previews (current-buffer))
      (should (equal (neoment-media-test-preview-requests)
                     '("https://new.example" "https://old.example"))))))

(ert-deftest neoment-media-auto-previews-in-flight-limit ()
  (neoment-media-test-preview
    (setq neoment-url-previews t
          neoment-url-preview-max-per-message 10)
    (neoment-media-test-on
        (neoment-media-test-ts-message
         "$m" (mapconcat (lambda (i) (format "https://%d.example" i)) (number-sequence 1 6) " "))
        nil
      (neoment-media--request-url-previews (current-buffer))
      (should (= (length (neoment-media-test-preview-requests)) 4))
      ;; One answer frees a slot for the next scan.
      (funcall (plist-get (neoment-media-test-preview-request) :callback) '(:ok nil))
      (neoment-media--request-url-previews (current-buffer))
      (should (= (length (neoment-media-test-preview-requests)) 5)))))

(ert-deftest neoment-media-auto-previews-encrypted-room ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (setf (neoment-room-encryption room) 'encrypted)
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (neoment-media--request-url-previews (current-buffer)))
    (should-not (neoment-media-test-preview-requests))))

(ert-deftest neoment-media-auto-previews-transient-failure-not-retried ()
  (neoment-media-test-preview
    (setq neoment-url-previews t
          neoment-media-test--previews
          '(("https://example.org" . (:error (:status 429 :errcode "M_LIMIT_EXCEEDED")))))
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (neoment-media--request-url-previews (current-buffer))
      (neoment-room-render-buffer)
      (neoment-media--request-url-previews (current-buffer)))
    (should (equal (neoment-media-test-preview-requests) '("https://example.org")))))

(ert-deftest neoment-media-auto-previews-rerender-uses-cache ()
  (neoment-media-test-preview
    (setq neoment-url-previews t
          neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (neoment-media--request-url-previews (current-buffer))
      (neoment-room-render-buffer)
      (should (equal (neoment-media-test-block-lines) '("▎ Example" "▎ An example page.")))
      (neoment-room-render-buffer)
      (neoment-media--request-url-previews (current-buffer))
      (should (equal (neoment-media-test-block-lines) '("▎ Example" "▎ An example page.")))
      (should (equal (neoment-media-test-preview-requests) '("https://example.org")))
      ;; An edit removing the link removes the block.
      (setf (neoment-message-content (neoment-room-get-message room "$m")) "no link now")
      (neoment-room-render-buffer)
      (should-not (neoment-media-test-block-lines)))))

(ert-deftest neoment-media-auto-previews-option-toggled ()
  (neoment-media-test-preview
    (neoment-media-test-cache "https://example.org" :title "Example")
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (let ((buffer (current-buffer)))
        (should-not (neoment-media-test-block-lines))
        (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
          (customize-set-variable 'neoment-url-previews t)
          (unwind-protect
              (progn
                (neoment-ui-flush)
                (with-current-buffer buffer
                  (should (equal (neoment-media-test-block-lines) '("▎ Example"))))
                (customize-set-variable 'neoment-url-previews nil)
                (neoment-ui-flush)
                (with-current-buffer buffer
                  (should-not (neoment-media-test-block-lines))))
            (set-default 'neoment-url-previews nil)))))))

;;;;; Review fixes

(defun neoment-media-test-line-text (&optional pos)
  "Return the text of the line at POS (default point), without properties."
  (save-excursion
    (when pos (goto-char pos))
    (buffer-substring-no-properties (line-beginning-position) (line-end-position))))

(defconst neoment-media-test-long-description
  (concat "Line one of the description is long enough to be filled over several "
          "lines, and then it goes on for a while longer.")
  "A description shown on two block lines.")

(defmacro neoment-media-test-block-message (&rest body)
  "Run BODY on a message with a link, a two-line preview block and reactions.
Point is at the start of the reaction line."
  (declare (indent 0))
  `(progn
     (setq neoment-url-previews t)
     (neoment-media-test-cache "https://example.org" :title "Example"
                               :description neoment-media-test-long-description)
     (neoment-media-test-on
         (neoment-media-test-ts-message "$m" "see https://example.org"
                                          :reactions '(("👍" ("$r" . "@b:s"))))
         "👍"
       (beginning-of-line)
       (should (= (length (neoment-media-test-block-lines)) 3))
       ,@body)))

(ert-deftest neoment-media-url-preview-anchor-line-after-block ()
  (neoment-media-test-preview
    (neoment-media-test-block-message
      (let ((line (neoment-media-test-line-text)))
        (should (string-search "👍" line))
        (neoment-room-render-buffer)
        (should (bolp))
        (should (equal (neoment-media-test-line-text) line))
        (should-not (get-text-property (point) 'neoment-url-preview))
        ;; Again: no drift over several renders.
        (neoment-room-render-buffer)
        (should (equal (neoment-media-test-line-text) line))))))

(ert-deftest neoment-media-url-preview-anchor-description-line ()
  (neoment-media-test-preview
    (neoment-media-test-block-message
      (forward-line -1)
      (forward-char 5)
      (should (get-text-property (point) 'neoment-url-preview))
      (let ((line (neoment-media-test-line-text)))
        (should-not (string-search "Example" line))
        (neoment-room-render-buffer)
        (should (equal (neoment-media-test-line-text) line))
        (should (= (current-column) 5))
        ;; The block goes away: point lands after the body.
        (setq neoment-url-previews nil)
        (neoment-room-render-buffer)
        (should-not (neoment-media-test-block-lines))
        (should (bolp))
        (should (string-search "👍" (neoment-media-test-line-text)))))))

(ert-deftest neoment-media-url-preview-anchor-window-start ()
  (neoment-media-test-preview
    (neoment-media-test-block-message
      ;; On the reaction line.
      (let ((line (neoment-media-test-line-text)))
        (set-window-start (selected-window) (point))
        (neoment-room-render-buffer)
        (should (equal (neoment-media-test-line-text (window-start)) line))
        (should (= (window-start) (save-excursion (goto-char (window-start))
                                                  (line-beginning-position)))))
      ;; On a description line of the block.
      (forward-line -1)
      (let ((line (neoment-media-test-line-text)))
        (should (get-text-property (point) 'neoment-url-preview))
        (set-window-start (selected-window) (point))
        (neoment-room-render-buffer)
        (should (equal (neoment-media-test-line-text (window-start)) line))
        (should (= (window-start) (save-excursion (goto-char (window-start))
                                                  (line-beginning-position))))))))

(ert-deftest neoment-media-encryption-learned-rerenders ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (neoment-media-test-cache "https://example.org" :title "Example")
    (setf (neoment-room-encryption room) nil)
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (let ((buffer (current-buffer)))
        (should-not (neoment-media-test-block-lines))
        (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
          (neoment-api-with-room-encryption room #'ignore)
          (funcall (plist-get (car (neoment-media-test-encryption-requests)) :callback)
                   '(:error (:status 404 :errcode "M_NOT_FOUND")))
          (neoment-ui-flush))
        (with-current-buffer buffer
          (should (equal (neoment-media-test-block-lines) '("▎ Example"))))))
    ;; A failed fetch learns nothing and re-renders nothing.
    (let ((refreshed nil))
      (cl-letf (((symbol-function 'neoment-room-refresh)
                 (lambda (room-id) (push room-id refreshed))))
        (setf (neoment-room-encryption room) nil
              neoment-media-test--encryption '(:error (:status 500 :errcode "M_UNKNOWN")))
        (neoment-api-with-room-encryption room #'ignore)
        (should-not refreshed)
        (setq neoment-media-test--encryption
              '(:error (:status 404 :errcode "M_NOT_FOUND")))
        (neoment-api-with-room-encryption room #'ignore)
        (should (equal refreshed '("!r:s")))))))

(ert-deftest neoment-media-preview-link-fetching-after-encryption ()
  (neoment-media-test-preview
    (neoment-media-test-preview-command
      (puthash "$n" (neoment-media-test-ts-message "$n" "next" :timestamp 2000)
               (neoment-room-messages room))
      (cl-flet ((answer ()
                  (funcall (plist-get (car (last (neoment-media-test-encryption-requests)))
                                      :callback)
                           '(:error (:status 404 :errcode "M_NOT_FOUND")))))
        (dolist (case '(stay leave minibuffer))
          (setf (neoment-room-encryption room) nil)
          (setq neoment-test--messages nil)
          (clrhash neoment-media--url-preview-requests)
          (neoment-media-test-on
              (neoment-media-test-ts-message "$m" "see https://example.org") "see"
            (neoment-room-preview-link)
            (should-not (neoment-test-message-p "Fetching preview..."))
            (pcase case
              ('stay (answer))
              ('leave (neoment-room-next-message) (answer))
              ('minibuffer
               (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t)))
                 (answer)))))
          ;; The preview is requested in every case.
          (should (gethash "https://example.org" neoment-media--url-preview-requests))
          (if (eq case 'stay)
              (should (neoment-test-message-p "Fetching preview..."))
            (should-not (neoment-test-message-p "Fetching preview..."))))))))

(ert-deftest neoment-media-preview-link-encryption-fetch-fails ()
  (neoment-media-test-preview
    (neoment-media-test-preview-command
      (dolist (err '((:status 500 :errcode "M_UNKNOWN") (:status nil :error "Network error")))
        (setq neoment-test--messages nil
              neoment-media-test--encryption (list :error err))
        (setf (neoment-room-encryption room) nil)
        (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org")
            "see"
          (neoment-room-preview-link))
        (should (neoment-test-message-p "Could not check whether the room is encrypted"))
        (should-not (neoment-test-message-p "URL previews are disabled in encrypted rooms")))
      (should-not (neoment-media-test-preview-requests)))))

(ert-deftest neoment-media-auto-previews-encryption-failure-remembered ()
  (neoment-media-test-preview
    (setq neoment-url-previews t
          neoment-media-test--encryption '(:error (:status 500 :errcode "M_UNKNOWN")))
    (setf (neoment-room-encryption room) nil)
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (neoment-media--request-url-previews (current-buffer))
      (should (= (length (neoment-media-test-encryption-requests)) 1))
      ;; Renders and scrolls do not fetch it again.
      (neoment-room-render-buffer)
      (neoment-media--request-url-previews (current-buffer))
      (neoment-media--url-previews-scrolled (selected-window) (window-start))
      (neoment-media--request-url-previews (current-buffer))
      (should (= (length (neoment-media-test-encryption-requests)) 1))
      ;; The command still does.
      (neoment-room-preview-link)
      (should (neoment-test-message-p "Could not check whether the room is encrypted"))
      (should (= (length (neoment-media-test-encryption-requests)) 2))
      ;; A client reset forgets the failure.
      (neoment-media--forget-url-previews)
      (neoment-media--request-url-previews (current-buffer))
      (should (= (length (neoment-media-test-encryption-requests)) 3))
      (should-not (neoment-media-test-preview-requests)))))

;; Issue #352: a failure of a send, or of the room information, does not
;; stop the automatic previews.
(ert-deftest neoment-media-auto-previews-after-failed-send-check ()
  (neoment-media-test-preview
    (setq neoment-url-previews t
          neoment-media-test--encryption '(:error (:status 500 :errcode "M_UNKNOWN")))
    (setf (neoment-room-encryption room) nil)
    (neoment-media-test-on (neoment-media-test-ts-message "$m" "see https://example.org") nil
      (neoment-api-send-event "!r:s" "m.room.message" nil #'ignore)
      (should (= (length (neoment-media-test-encryption-requests)) 1))
      (neoment-media--request-url-previews (current-buffer))
      (should (= (length (neoment-media-test-encryption-requests)) 2)))))

(ert-deftest neoment-media-preview-popup-replaced-by-other-object ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (let ((neoment-media-test--gui t))
      (neoment-media-test-preview-command
        (neoment-media-test-on
            (neoment-media-test-ts-message "$m" "see https://example.org then https://b.example"
                                             :reactions '(("👍" ("$r" . "@b:s"))))
            "https://example.org"
          (let ((link-start (point)))
            (neoment-room-preview-link)
            (should (eq (car (nth 2 neoment-media--popup)) :url-preview))
            ;; The previewed link, plain text and the link again keep it.
            (neoment-media--post-command)
            (should (eq (car (nth 2 neoment-media--popup)) :url-preview))
            (search-forward "then")
            (neoment-media--post-command)
            (should (eq (car (nth 2 neoment-media--popup)) :url-preview))
            (goto-char link-start)
            (neoment-media--post-command)
            (should (eq (car (nth 2 neoment-media--popup)) :url-preview))
            ;; Another link of the message shows its URL instead.
            (search-forward "https://b")
            (goto-char (match-beginning 0))
            (setq echoed nil)
            (neoment-media--post-command)
            (should (eq (nth 2 neoment-media--popup)
                        (get-text-property (point) 'neoment-link)))
            (should (member "https://b.example" echoed))
            ;; So does a reaction.
            (goto-char link-start)
            (neoment-room-preview-link)
            (should (eq (car (nth 2 neoment-media--popup)) :url-preview))
            (search-forward "👍")
            (goto-char (match-beginning 0))
            (setq shown nil)
            (neoment-media--post-command)
            (should (eq (nth 2 neoment-media--popup)
                        (get-text-property (point) 'neoment-reaction)))
            (should shown)))))))

(ert-deftest neoment-media-preview-link-refused-link-at-point ()
  (neoment-media-test-preview
    (setq neoment-media-test--previews `(("https://example.org" . ,neoment-media-test-example)))
    (neoment-media-test-preview-command
      (pcase-dolist (`(,content . ,word)
                     '(("see https://matrix.to/#/#dev:s and https://example.org"
                        . "https://matrix")
                       ("hi [Alice](https://matrix.to/#/@alice:s) https://example.org"
                        . "Alice")
                       ("get [files](ftp://files.example/x) or https://example.org" . "files")))
        (neoment-media-test-on (neoment-media-test-ts-message "$m" content) word
          (should (get-text-property (point) 'neoment-link))
          (neoment-room-preview-link)))
      (should (= 3 (cl-count "[Neoment] This link cannot be previewed" neoment-test--messages
                             :test #'equal)))
      (should-not asked)
      (should-not (neoment-media-test-preview-requests)))))

(ert-deftest neoment-media-auto-previews-scroll-hook ()
  (neoment-media-test-preview
    (setq neoment-url-previews t)
    (let ((messages (neoment-room-messages room)))
      (puthash "$old" (neoment-media-test-ts-message "$old" "see https://old.example"
                                                       :timestamp 1)
               messages)
      (dotimes (i 120)
        (puthash (format "$f%03d" i)
                 (neoment-media-test-ts-message (format "$f%03d" i) (format "filler %03d" i)
                                                  :timestamp (+ 10 i))
                 messages)))
    (neoment-media-test-on
        (neoment-media-test-ts-message "$m" "see https://new.example" :timestamp 1000)
        nil
      (goto-char (point-max))
      (recenter -1)
      (redisplay)
      (neoment-media--request-url-previews (current-buffer))
      (should (equal (neoment-media-test-preview-requests) '("https://new.example")))
      (should (local-variable-p 'window-scroll-functions))
      (should (memq #'neoment-media--url-previews-scrolled window-scroll-functions))
      (when (timerp neoment-media--url-preview-timer)
        (cancel-timer neoment-media--url-preview-timer))
      (setq neoment-media--url-preview-timer nil)
      ;; Scrolling to the top runs the hook, which schedules one scan.
      (goto-char (point-min))
      (set-window-start (selected-window) (point-min))
      (run-hook-with-args 'window-scroll-functions (selected-window) (point-min))
      (let ((timer neoment-media--url-preview-timer))
        (should (timerp timer))
        (should (equal (neoment-media-test-preview-requests) '("https://new.example")))
        ;; The scan runs once the scrolling stops.
        (cancel-timer timer)
        (apply (timer--function timer) (timer--args timer)))
      (should (equal (neoment-media-test-preview-requests)
                     '("https://new.example" "https://old.example"))))))

;;;; Permalinks (issue #321)

(defmacro neoment-media-test-permalinks (&rest body)
  "Run BODY in `neoment-media-test-browse' recording opened permalinks.
The permalinks opened in Neoment are recorded into `opened'."
  (declare (indent 0))
  `(let ((opened nil))
     (require 'neoment-permalink)
     (neoment-media-test-browse "b — https://matrix.to/#/!abc:s/$ev1"
       (cl-letf (((symbol-function 'neoment-permalink--open)
                  (lambda (link) (push link opened))))
         ,@body))))

(ert-deftest neoment-media-open-permalink ()
  (neoment-media-test
    (save-window-excursion
      ;; An event link at point opens in Neoment, not in a browser.
      (neoment-media-test-permalinks
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "see [this](https://matrix.to/#/!abc:s/$ev1?via=s) here")
            "this"
          (neoment-room-open-attachment))
        (should (equal opened '((:room "!abc:s" :event "$ev1" :via ("s")))))
        (should-not browsed))
      ;; Chosen from several links.
      (neoment-media-test-permalinks
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "[a](https://a.example) or [b](https://matrix.to/#/!abc:s/$ev1)")
            "or"
          (neoment-room-open-attachment))
        (should asked)
        (should (equal opened '((:room "!abc:s" :event "$ev1" :via nil))))
        (should-not browsed))
      ;; A user link is no permalink.
      (neoment-media-test-permalinks
        (neoment-media-test-on
            (neoment-media-test-text-message
             "$m" "see [this](https://matrix.to/#/@alice:s) here")
            "this"
          (neoment-room-open-attachment))
        (should-not opened)
        (should (equal browsed '("https://matrix.to/#/@alice:s"))))
      ;; O keeps running a program on it.
      (neoment-media-test-permalinks
        (let (ran)
          (cl-letf (((symbol-function 'neoment-media--open-url-with)
                     (lambda (url) (push url ran))))
            (neoment-media-test-on
                (neoment-media-test-text-message
                 "$m" "see [this](https://matrix.to/#/!abc:s/$ev1) here")
                "this"
              (neoment-room-open-attachment-with)))
          (should (equal ran '("https://matrix.to/#/!abc:s/$ev1")))
          (should-not opened))))))

(ert-deftest neoment-media-permalinks-in-browser-option ()
  (neoment-media-test
    (save-window-excursion
      (neoment-media-test-permalinks
        (let ((neoment-open-permalinks-in-emacs nil))
          (neoment-media-test-on
              (neoment-media-test-text-message
               "$m" "see [this](https://matrix.to/#/!abc:s/$ev1) here")
              "this"
            (neoment-room-open-attachment)))
        (should-not opened)
        (should (equal browsed '("https://matrix.to/#/!abc:s/$ev1")))))))

;;;; Encrypted attachments

(defvar neoment-media-test--status 'ready
  "What `neoment-crypto-status' returns.")

(defvar neoment-media-test--given nil
  "The (ENCRYPTION SOURCE TARGET) given to the helper, newest first.")

(defvar neoment-media-test--helper nil
  "Function that decrypts, called with SOURCE, TARGET and the callback.")

(defun neoment-media-test-decrypt (_source target callback)
  "Create TARGET, readable by all, and call CALLBACK."
  (with-file-modes #o644
    (write-region "plain" nil target nil 'silent))
  (funcall callback '(:ok nil)))

(defun neoment-media-test-fail (code)
  "Return a helper that leaves a partial file and fails with CODE."
  (lambda (_source target callback)
    (write-region "partial" nil target nil 'silent)
    (funcall callback `(:error (:error ,(concat "Text of " code) :code ,code)))))

(defmacro neoment-media-test-encrypted (&rest body)
  "Run BODY as in `neoment-media-test' with a stubbed encryption helper."
  (declare (indent 0))
  `(neoment-media-test
     (let ((neoment-crypto-program "sh")
           (neoment-media-test--status 'ready)
           (neoment-media-test--given nil)
           (neoment-media-test--helper #'neoment-media-test-decrypt)
           (neoment-media--undecryptable (make-hash-table :test 'equal))
           (neoment-media--waiting-rooms nil)
           (neoment-decrypt--files nil)
           (neoment-decrypt--sent-file nil)
           (neoment-decrypt--status 'ready)
           (scroll-margin 0))
       (cl-letf (((symbol-function 'neoment-crypto-status)
                  (lambda () neoment-media-test--status))
                 ((symbol-function 'neoment-crypto-decrypt-file)
                  (lambda (encryption source target callback)
                    (push (list encryption source target) neoment-media-test--given)
                    (funcall neoment-media-test--helper source target callback)
                    (length neoment-media-test--given)))
                 ((symbol-function 'neoment--defer) #'funcall))
         (save-window-excursion ,@body)))))

(defun neoment-media-test-set-status (status)
  "Make STATUS the one of the helper."
  (setq neoment-media-test--status status)
  (run-hooks 'neoment-crypto-status-functions))

(defun neoment-media-test-encrypted-message (type filename &rest content)
  "Return an encrypted message with the file FILENAME of TYPE and CONTENT."
  (neoment-message--create
   :id "$f" :sender "@a:s" :content "caption" :timestamp 1000 :encrypted t
   :attachment (neoment-events--content-attachment
                `((file . ,(neoment-test-file "mxc://s/enc")) (filename . ,filename) ,@content)
                type)))

(defun neoment-media-test-files ()
  "Return the names of all media files."
  (directory-files (neoment-storage-media-dir) nil directory-files-no-dot-files-regexp))

(defun neoment-media-test-downloads ()
  "Return the media ids that were requested, oldest first."
  (mapcar (lambda (request) (file-name-nondirectory (plist-get request :url)))
          (seq-filter (lambda (request) (eq (plist-get request :as) 'file))
                      neoment-test--requests)))

(defun neoment-media-test-contents (file)
  "Return the contents of FILE."
  (with-temp-buffer (insert-file-contents file) (buffer-string)))

(defmacro neoment-media-test-commands (&rest body)
  "Run BODY with the attachment commands stubbed.
`shown' holds the files that a program or a buffer got, newest first, and
`target' is where files are saved."
  (declare (indent 0))
  `(let* ((shown nil)
          (target (expand-file-name "saved" user-emacs-directory))
          (neoment-on-open-attachment-function (lambda (path _) (push path shown))))
     (cl-letf (((symbol-function 'neoment-media--open-with) (lambda (path _) (push path shown)))
               ((symbol-function 'neoment-media--show-image-buffer)
                (lambda (path _) (push path shown)))
               ((symbol-function 'read-file-name) (lambda (&rest _) target)))
       ,@body)))

(defconst neoment-media-test-all-commands
  '(neoment-room-open-attachment neoment-room-open-attachment-with
    neoment-room-image-open neoment-room-save-attachment)
  "The commands that download an attachment.")

(ert-deftest neoment-media-encrypted-commands ()
  (dolist (command neoment-media-test-all-commands)
    (neoment-media-test-encrypted
      (neoment-media-test-commands
        (let ((buffer (neoment-media-test-buffer
                       (neoment-media-test-encrypted-message 'image "report.pdf"))))
          (unwind-protect
              (progn
                (with-file-modes #o644 (funcall command))
                (let ((files (neoment-media-test-files)))
                  (should (= (length files) 1))
                  (should (neoment-media-test-hashed-p (car files) "report" ".pdf"))
                  (let ((file (expand-file-name (car files) (neoment-storage-media-dir))))
                    (should (= (file-modes file) #o600))
                    (should (equal (neoment-media-test-contents file) "plain"))
                    (if (eq command 'neoment-room-save-attachment)
                        (progn (should (equal (neoment-media-test-contents target) "plain"))
                               (should (= (file-modes target) #o644)))
                      (should (equal shown (list file)))
                      (unless (eq command 'neoment-room-image-open)
                        (should (neoment-test-message-p
                                 "Fetching attachment report.pdf..."))))))
                (should (equal (car (car neoment-media-test--given)) neoment-test-encryption))
                ;; Again, without a helper.
                (setq neoment-media-test--status 'off
                      target (concat target "2"))
                (funcall command)
                (should (= (length neoment-media-test--given) 1))
                (should (equal (neoment-media-test-downloads) '("enc"))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-encrypted-audio ()
  (neoment-media-test-encrypted
    (let ((played nil)
          (system-type 'gnu/linux)
          (buffer (neoment-media-test-buffer
                   (neoment-media-test-encrypted-message 'audio "a.ogg"))))
      (unwind-protect
          (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) "/usr/bin/mpv"))
                    ((symbol-function 'neoment-player-play) (lambda (file) (push file played))))
            (neoment-room-open-attachment)
            (should (equal (neoment-media-test-contents (car played)) "plain")))
        (kill-buffer buffer)))))

(ert-deftest neoment-media-encrypted-errors ()
  (dolist (command neoment-media-test-all-commands)
    (dolist (code '("wrong_hash" "file_error" "bad_request" nil))
      (neoment-media-test-encrypted
        (neoment-media-test-commands
          (let ((buffer (neoment-media-test-buffer
                         (neoment-media-test-encrypted-message 'image "report.pdf")))
                (answer neoment-media-test--http))
            (unwind-protect
                (progn
                  (if code
                      (setq neoment-media-test--helper (neoment-media-test-fail code))
                    (setq neoment-media-test--http (lambda (_) '(:error (:error "Text of ")))))
                  (funcall command)
                  (should (neoment-test-message-p
                           (concat "Error fetching attachment: Text of " code)))
                  (should-not shown)
                  (should-not (file-exists-p target))
                  (should-not (neoment-media-test-files))
                  ;; The command tries again.
                  (setq neoment-media-test--helper #'neoment-media-test-decrypt
                        neoment-media-test--http answer)
                  (funcall command)
                  (should (= (length (neoment-media-test-files)) 1)))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-encrypted-without-helper ()
  (dolist (command neoment-media-test-all-commands)
    (pcase-dolist (`(,status ,program ,text)
                   '((off nil "Unable to decrypt: encryption support is not installed")
                     (off "neoment-crypto"
                          "Unable to decrypt: encryption support is not installed (M-x neoment-crypto-install)")
                     (starting "sh" "Unable to decrypt yet: encryption is starting")
                     (off "sh" "Unable to decrypt: encryption is off")))
      (neoment-media-test-encrypted
        (neoment-media-test-commands
          (let ((neoment-crypto-program program)
                ;; Without a `neoment-crypto' of the user.
                (exec-path (seq-remove (lambda (directory)
                                         (and directory
                                              (file-exists-p (expand-file-name "neoment-crypto"
                                                                               directory))))
                                       exec-path))
                (buffer (neoment-media-test-buffer
                         (neoment-media-test-encrypted-message 'image "report.pdf"))))
            (unwind-protect
                (progn
                  (setq neoment-media-test--status status)
                  (funcall command)
                  (should (neoment-test-message-p (concat "Error fetching attachment: " text)))
                  (should-not (neoment-media-test-downloads))
                  (should-not shown)
                  (should-not (file-exists-p target)))
              (kill-buffer buffer))))))))

(ert-deftest neoment-media-encrypted-asked-twice ()
  (neoment-media-test-encrypted
    (let ((results nil) (answer nil)
          (http neoment-media-test--http))
      (setq neoment-media-test--http (lambda (_) 'pending)
            neoment-media-test--helper (lambda (&rest args) (setq answer args)))
      (cl-flet ((download ()
                  (neoment-media-download "mxc://s/a" "a.pdf" (lambda (r) (push r results))
                                          neoment-test-encryption)))
        (download)
        (download)
        (let ((request (car neoment-test--requests)))
          (funcall (plist-get request :callback) (funcall http request)))
        (download)
        (apply #'neoment-media-test-decrypt answer)
        (should (= (length results) 3))
        (should (= (length (seq-uniq results)) 1))
        (should (equal (neoment-media-test-downloads) '("a")))
        (should (= (length neoment-media-test--given) 1))))))

(ert-deftest neoment-media-encrypted-same-url ()
  (neoment-media-test-encrypted
    (let ((files nil))
      (dolist (encryption (list nil neoment-test-encryption
                                (plist-put (copy-sequence neoment-test-encryption)
                                           :key (make-string 43 ?A))
                                (plist-put (copy-sequence neoment-test-encryption)
                                           :iv (make-string 22 ?A))
                                (plist-put (copy-sequence neoment-test-encryption)
                                           :sha256 (make-string 43 ?A))))
        (neoment-media-download "mxc://s/a" "a.pdf" (lambda (r) (push (plist-get r :ok) files))
                                encryption))
      (should (= (length (seq-uniq files)) 5))
      (should (equal (mapcar #'neoment-media-test-contents (reverse files))
                     '("data" "plain" "plain" "plain" "plain"))))))

(ert-deftest neoment-media-downloads-end-with-the-session ()
  ;; The helper must be gone before its files are deleted.
  (dolist (hook '(neoment-http-shutdown-hook neoment-client-reset-hook))
    (should (> (seq-position (default-value hook) #'neoment-media--forget-downloads)
               (seq-position (default-value hook) #'neoment-crypto-stop))))
  (dolist (encryption (list nil neoment-test-encryption))
    (neoment-media-test-encrypted
      (let ((results nil) (cancelled 0)
            (http neoment-media-test--http))
        (cl-flet ((download ()
                    (neoment-media-download "mxc://s/a" "a.pdf" (lambda (r) (push r results))
                                            encryption)))
          (setq neoment-media-test--http
                (lambda (args)
                  (write-region "part" nil (plist-get args :output-file) nil 'silent)
                  'pending))
          (cl-letf (((symbol-function 'neoment-http-cancel-function)
                     (lambda (_) (lambda () (cl-incf cancelled)))))
            (download)
            (should (= (length (neoment-media-test-files)) 1))
            (neoment-client-reset "https://hs.example"))
          (should (= cancelled 1))
          (should-not (neoment-media-test-files))
          (should (zerop (hash-table-count neoment-media--downloads)))
          (neoment-test-new-client)
          (setq neoment-media-test--http http)
          (download)
          (should (= (length results) 1))
          (should (plist-get (car results) :ok)))))))

;; The helper gets names as UTF-8, whatever the coding system of file names.
(ert-deftest neoment-media-encrypted-partial-file-names ()
  (neoment-media-test-encrypted
    (let ((results nil) (answers nil)
          (http neoment-media-test--http))
      (setq neoment-media-test--http (lambda (_) 'pending)
            neoment-media-test--helper (lambda (&rest args) (push args answers)))
      ;; Two files of one media at once.
      (dolist (name '("résumé.pdf" "image"))
        (neoment-media-download "mxc://s/a" name (lambda (r) (push (plist-get r :ok) results))
                                neoment-test-encryption))
      (dolist (request neoment-test--requests)
        (funcall (plist-get request :callback) (funcall http request)))
      (while answers
        (apply #'neoment-media-test-decrypt (pop answers)))
      (should (= (length (seq-uniq results)) 2))
      (should (seq-some (lambda (path) (string-search "/résumé-" path)) results))
      (let ((names (mapcan (lambda (given) (mapcar #'file-name-nondirectory (cdr given)))
                           neoment-media-test--given)))
        (should (= (length (seq-uniq names)) 4))
        (dolist (name names)
          (should (string-match-p "\\`[0-9a-f]+\\(\\.plain\\)?\\.part\\'" name))))
      (should (= (length (neoment-media-test-files)) 2)))))

(ert-deftest neoment-media-save-error-text ()
  (dolist (encrypted '(t nil))
    (neoment-media-test-encrypted
      (neoment-media-test-commands
        (let* ((message (neoment-media-test-encrypted-message 'image "report.pdf"))
               (attachment (neoment-message-attachment message))
               (texts nil))
          (setq target (expand-file-name "missing/saved" user-emacs-directory))
          (unless encrypted
            (setf (neoment-message-attachment message)
                  (plist-put attachment :encryption nil)))
          (let ((buffer (neoment-media-test-buffer message)))
            (cl-letf (((symbol-function 'message)
                       (lambda (format &rest args)
                         (push (apply #'format-message format args) texts))))
              (neoment-room-save-attachment))
            (should (= (length texts) 1))
            (should (string-prefix-p "[Neoment] Error in request callback: " (car texts)))
            (should-not neoment-test--messages)
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-callbacks-are-independent ()
  (dolist (encryption (list nil neoment-test-encryption))
    (dolist (condition '(error quit))
      (neoment-media-test-encrypted
        (let ((called 0) (http neoment-media-test--http))
          (setq neoment-media-test--http (lambda (_) 'pending))
          (dotimes (_ 2)
            (neoment-media-download "mxc://s/a" "a" (lambda (_)
                                                     (cl-incf called)
                                                     (signal condition nil))
                                    encryption))
          (let ((request (car neoment-test--requests)))
            (funcall (plist-get request :callback) (funcall http request)))
          (should (= called 2)))))))

(ert-deftest neoment-media-failed-rename ()
  (dolist (encryption (list nil neoment-test-encryption))
    (neoment-media-test-encrypted
      (let ((results nil) (http neoment-media-test--http))
        (setq neoment-media-test--http (lambda (_) 'pending))
        (dotimes (_ 2)
          (neoment-media-download "mxc://s/a" "a" (lambda (r) (push r results)) encryption))
        (cl-letf (((symbol-function 'rename-file)
                   (lambda (&rest _) (signal 'file-error '("Renaming" "Disk full")))))
          (let ((request (car neoment-test--requests)))
            (funcall (plist-get request :callback) (funcall http request))))
        (should (equal results (make-list 2 '(:error (:error "Renaming: Disk full")))))
        (should-not (neoment-media-test-files))))))

;;;;; Inline images

(defmacro neoment-media-test-inline (message &rest body)
  "Run BODY in the room buffer of the encrypted MESSAGE in a GUI frame."
  (declare (indent 1))
  `(neoment-media-test-encrypted
     (neoment-media-test-gui
       (let ((buffer (neoment-media-test-buffer ,message)))
         (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
           (unwind-protect (progn ,@body)
             (kill-buffer buffer)))))))

(defun neoment-media-test-shown-image ()
  "Return the file of the inline image of the message $f, or nil."
  (when-let* ((pos (neoment-room--image-position "$f")))
    (get-text-property pos 'neoment-image-file)))

(ert-deftest neoment-media-encrypted-inline-image ()
  (neoment-media-test-inline
      (neoment-media-test-encrypted-message 'image "cat.png" '(info . ((w . 5) (h . 2))))
    (should (equal (neoment-media-test-contents (neoment-media-test-shown-image)) "plain"))
    ;; The size of the event caps the one of the window.
    (should (= (neoment-media-test-height "$f") 2))
    (should (> (neoment-media-test-expected-height neoment-media-image-default-height) 2))
    ;; From the header line, the bubble line and the image line.
    (let ((image-line (save-excursion (goto-char (neoment-room--image-position "$f"))
                                      (line-beginning-position))))
      (goto-char (point-min))
      (forward-line 1)
      (while (<= (point) image-line)
        (should (= (neoment-media--image-fraction "$f") neoment-media-image-default-height))
        (neoment-room-toggle-image-zoom)
        (should (= (neoment-media--image-fraction "$f") 1.0))
        (neoment-room-toggle-image-zoom)
        (forward-line 1))
      (goto-char image-line)
      (neoment-room-image-enlarge)
      (should (> (neoment-media--image-fraction "$f") neoment-media-image-default-height))
      (neoment-room-image-shrink)
      (should (= (neoment-media--image-fraction "$f") neoment-media-image-default-height))
      (neoment-media-test-commands
        (call-interactively (key-binding "o"))
        (should (equal (neoment-media-test-contents (car shown)) "plain"))))
    (neoment-room-render-buffer)
    (should (neoment-media-test-shown-image))
    (should (equal (neoment-media-test-downloads) '("enc" "enc")))))

(ert-deftest neoment-media-encrypted-thumbnails ()
  (let ((info `(info . ((thumbnail_file . ,(neoment-test-file "mxc://s/thumb"))))))
    (dolist (message (list (neoment-media-test-encrypted-message 'video "v.mp4" info)
                           (neoment-media-test-encrypted-message
                            'location nil '(geo_uri . "geo:1,2") info)))
      (neoment-media-test-inline message
        (should (equal (neoment-media-test-contents (neoment-media-test-shown-image)) "plain"))
        (should (equal (neoment-media-test-downloads) '("thumb")))
        (should-not (neoment-test-requests-to "/thumbnail/")))))
  (neoment-media-test-inline (neoment-media-test-encrypted-message 'video "v.mp4")
    (should (string-search "v.mp4" (buffer-string)))
    (should-not (neoment-media-test-shown-image))
    (should-not (neoment-media-test-downloads))))

(ert-deftest neoment-media-encrypted-inline-terminal ()
  (neoment-media-test-encrypted
    (let ((buffer (neoment-media-test-buffer
                   (neoment-media-test-encrypted-message 'image "cat.png"))))
      (should-not (neoment-media-test-downloads))
      (neoment-media-test-set-status 'starting)
      (should-not neoment-media--waiting-rooms)
      (kill-buffer buffer))))

(ert-deftest neoment-media-encrypted-inline-image-fails-once ()
  (dolist (code '("wrong_hash" "crashed"))
    (neoment-media-test-encrypted
      (setq neoment-media-test--helper (neoment-media-test-fail code))
      (neoment-media-test-gui
        (let ((buffer (neoment-media-test-buffer
                       (neoment-media-test-encrypted-message 'image "cat.png"))))
          (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
            (dotimes (_ 9) (neoment-room-render-buffer)))
          (should (equal (neoment-media-test-downloads) '("enc")))
          (should-not neoment-test--messages)
          (should-not neoment-media--waiting-rooms)
          (should (string-search "Image: cat.png" (buffer-string)))
          (neoment-media-test-commands
            (setq neoment-media-test--helper #'neoment-media-test-decrypt)
            (goto-char (point-min))
            (forward-line 1)
            (neoment-room-open-attachment)
            (should (= (length shown) 1)))
          ;; Forgotten with the session.
          (neoment-media--forget-downloads)
          (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
            (neoment-room-render-buffer))
          (should (neoment-media-test-shown-image))
          (kill-buffer buffer))))))

(ert-deftest neoment-media-encrypted-inline-image-stays-after-failed-command ()
  (neoment-media-test-inline (neoment-media-test-encrypted-message 'image "cat.png")
    (should (neoment-media-test-shown-image))
    (setq neoment-media-test--helper (neoment-media-test-fail "file_error"))
    (neoment-media-test-commands
      (neoment-room-open-attachment)
      (should-not shown))
    (neoment-room-render-buffer)
    (should (neoment-media-test-shown-image))))

(ert-deftest neoment-media-encrypted-inline-image-after-successful-command ()
  (neoment-media-test-encrypted
    (setq neoment-media-test--helper (neoment-media-test-fail "file_error"))
    (neoment-media-test-gui
      (let ((buffer (neoment-media-test-buffer
                     (neoment-media-test-encrypted-message 'image "cat.png"))))
        (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
          (should-not (neoment-media-test-shown-image))
          (setq neoment-media-test--helper #'neoment-media-test-decrypt)
          (neoment-media-test-commands
            (neoment-room-open-attachment)
            (should (= (length shown) 1)))
          (neoment-room-render-buffer)
          (should (neoment-media-test-shown-image)))
        (kill-buffer buffer)))))

(ert-deftest neoment-media-encrypted-inline-image-retries-http ()
  ;; As a plain image does.
  (neoment-media-test-encrypted
    (setq neoment-media-test--http (lambda (_) '(:error (:status 404))))
    (neoment-media-test-gui
      (let ((buffer (neoment-media-test-buffer
                     (neoment-media-test-encrypted-message 'image "cat.png"))))
        (neoment-media-add-images)
        (should (= (length (neoment-media-test-downloads)) 2))
        (kill-buffer buffer)))))

(ert-deftest neoment-media-encrypted-inline-image-waits-for-helper ()
  (dolist (when '(before during))
    (neoment-media-test-encrypted
      (let* ((changed nil)
             (neoment-client-room-changed-functions
              (list (lambda (id)
                      (push id changed)
                      (neoment-room-render-buffer)))))
        (if (eq when 'before)
            (setq neoment-media-test--status 'starting)
          ;; It goes away while the image is at the helper.
          (setq neoment-media-test--helper #'ignore))
        (neoment-media-test-gui
          (let ((buffer (neoment-media-test-buffer
                         (neoment-media-test-encrypted-message 'image "cat.png"))))
            (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
              (neoment-media-test-set-status 'starting)
              (should-not (neoment-media-test-shown-image))
              (should-not changed)
              (should-not (neoment-media-test-files))
              (should (= (length (neoment-media-test-downloads)) (if (eq when 'before) 0 1)))
              (setq neoment-media-test--helper #'neoment-media-test-decrypt)
              (neoment-media-test-set-status 'ready)
              (should (equal changed '("!r:s")))
              (should (neoment-media-test-shown-image))
              (neoment-media-test-set-status 'ready)
              (should (= (length changed) 1))
              (should-not neoment-test--messages))
            (kill-buffer buffer)))))))

;; The errors of the old helper come after the new one is ready.
(ert-deftest neoment-media-encrypted-inline-image-lost-late ()
  (neoment-media-test-encrypted
    (let* ((later nil) (changed 0)
           (neoment-client-room-changed-functions
            (list (lambda (_)
                    (cl-incf changed)
                    (neoment-room-render-buffer)))))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (function &rest args)
                   (setq later (append later (list (cons function args))))))
                ((symbol-function 'neoment-room-mark-read) #'ignore))
        (setq neoment-media-test--helper #'ignore)
        (neoment-media-test-gui
          (let ((buffer (neoment-media-test-buffer
                         (neoment-media-test-encrypted-message 'image "cat.png"))))
            (neoment-media-test-set-status 'starting)
            (setq neoment-media-test--helper #'neoment-media-test-decrypt)
            (neoment-media-test-set-status 'ready)
            (while later
              (apply (pop later)))
            (should (neoment-media-test-shown-image))
            (should-not neoment-media--waiting-rooms)
            (should (= changed 1))
            (kill-buffer buffer)))))))

(ert-deftest neoment-media-encrypted-thread-and-preview ()
  (neoment-media-test-encrypted
    (neoment-media-test-gui
      (let ((message (neoment-media-test-encrypted-message 'image "cat.png"))
            (preview (neoment-room--create :id "!p:s" :name "P" :is-tracked t))
            (thread (generate-new-buffer "neoment-media-test")))
        (setf (neoment-message-thread-root-id message) "$root")
        (puthash "$f" message (neoment-room-messages (neoment-get-room "!r:s")))
        (puthash "$f" (copy-neoment-message message) (neoment-room-messages preview))
        (setf (neoment-message-thread-root-id (neoment-room-get-message preview "$f")) nil)
        (unwind-protect
            (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
              (neoment-room--setup-buffer thread "!r:s" "$root")
              (switch-to-buffer thread)
              (neoment-room-render-buffer)
              (should (neoment-media-test-shown-image))
              (with-temp-buffer
                (switch-to-buffer (current-buffer))
                (setq-local neoment-preview--room preview)
                (insert (neoment-room-render-room preview nil t))
                (neoment-media-add-images)
                (should (neoment-media-test-shown-image))
                (neoment-media-test-commands
                  (goto-char (point-min))
                  (forward-line 1)
                  (neoment-room-open-attachment)
                  (should (= (length shown) 1)))))
          (kill-buffer thread))))))

(provide 'neoment-media-test)
;;; neoment-media-test.el ends here
