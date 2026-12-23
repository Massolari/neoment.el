;;; neoment-foundation-test.el --- Tests for config, faces, HTTP and storage  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 1 of the port: configuration, messages, faces, the HTTP layer
;; and storage.

;;; Code:

(require 'test-helper)
(require 'neoment-config)
(require 'neoment-notify)
(require 'neoment-faces)
(require 'neoment-http)
(require 'neoment-storage)

;;;; Config

(ert-deftest neoment-config-defaults ()
  (should (eq (default-value 'neoment-save-session) t))
  (should (eq (default-value 'neoment-desktop-notifications-enabled) t))
  (should (eq (default-value 'neoment-rooms-room-title-format) 'room_space))
  (should (eq (default-value 'neoment-rooms-display-last-message) 'message))
  (should (null (default-value 'neoment-login-method)))
  (should (equal (neoment-icon 'dot) "•"))
  (should-not (boundp 'neoment-desktop-notifications-source))
  (should-not (boundp 'neoment-desktop-notifications-rooms)))

(ert-deftest neoment-config-invalid-login-method-warns ()
  (let ((warnings nil)
        (neoment-login-method 'foo))
    (cl-letf (((symbol-function 'display-warning)
               (lambda (_type msg &rest _) (push msg warnings))))
      (should-not (neoment-config-validate)))
    (should (= (length warnings) 1))
    (should (string-match-p "neoment-login-method" (car warnings)))))

(ert-deftest neoment-config-forget-on-leave ()
  (should (eq (default-value 'neoment-forget-on-leave) 'ask))
  (let ((warnings nil))
    (cl-letf (((symbol-function 'display-warning)
               (lambda (_type msg &rest _) (push msg warnings))))
      (dolist (neoment-forget-on-leave '(ask t nil))
        (should (neoment-config-validate)))
      (should-not warnings)
      (let ((neoment-forget-on-leave 'always))
        (should-not (neoment-config-validate))))
    (should (= (length warnings) 1))
    (should (string-match-p "neoment-forget-on-leave" (car warnings)))))

(ert-deftest neoment-config-reload-message ()
  (neoment-test-with-messages
    (neoment-reload-config)
    (should (neoment-test-message-p "Configuration reloaded"))))

(ert-deftest neoment-config-icon-override ()
  (let ((neoment-icons '((room . "#"))))
    (should (equal (neoment-icon 'room) "#"))
    (should (equal (neoment-icon 'dot) "•"))))

;;;; Notifier

(ert-deftest neoment-notify-custom-notifier ()
  (let* ((got nil)
         (neoment-notifier (lambda (msg level) (push (list msg level) got))))
    (neoment-notify--message "hello" 'warn)
    (neoment-notify--message "plain")
    (should (equal (reverse got)
                   '(("[Neoment] hello" warn) ("[Neoment] plain" info))))))

;;;; Faces

(ert-deftest neoment-faces-border-matches-content ()
  (let ((old-content (face-attribute 'neoment-bubble-content :background))
        (old-default (face-attribute 'default :background)))
    (unwind-protect
        (progn
          (set-face-attribute 'neoment-bubble-content nil :background "#123456")
          (set-face-attribute 'default nil :background "#000000")
          (neoment-faces--update)
          (should (equal (face-attribute 'neoment-bubble-border :foreground)
                         "#123456"))
          (should (equal (face-attribute 'neoment-bubble-border :background)
                         "#000000")))
      (set-face-attribute 'neoment-bubble-content nil :background old-content)
      (set-face-attribute 'default nil :background old-default))))

(ert-deftest neoment-faces-twenty-user-faces ()
  (dotimes (i 20)
    (should (facep (intern (format "neoment-user-%d" (1+ i))))))
  (should (eq (neoment-faces-user-face 20) 'neoment-user-1)))

(ert-deftest neoment-faces-bubble-edge-fallback ()
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
            ((symbol-function 'char-displayable-p) (lambda (&rest _) nil)))
    (should (equal (neoment-faces-bubble-edges) '("▐" . "▌")))
    (let* ((neoment--bubble-edges (neoment-faces-bubble-edges))
           (bubble (neoment-faces-bubble "x")))
      (should (equal (substring-no-properties bubble) "▐x▌"))
      (should (eq (get-text-property 0 'face bubble) 'neoment-bubble-border))
      (should (eq (get-text-property 1 'face bubble) 'neoment-bubble-content))
      (should (eq (get-text-property 2 'face bubble) 'neoment-bubble-border))))
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
            ((symbol-function 'char-displayable-p) (lambda (&rest _) t)))
    (should (equal (neoment-faces-bubble-edges) '("" . ""))))
  ;; Terminal frames keep the Nerd Font glyphs.
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil))
            ((symbol-function 'char-displayable-p) (lambda (&rest _) nil)))
    (should (equal (neoment-faces-bubble-edges) '("" . "")))))

;;;; Bubble cap images

(ert-deftest neoment-faces-cap-image-spec ()
  (clrhash neoment-faces--cap-images)
  (let ((left (neoment-faces--cap-image 'left neoment-faces-bubble-edges-nerd 8 14 4))
        (right (neoment-faces--cap-image 'right neoment-faces-bubble-edges-nerd 8 14 4)))
    (dolist (img (list left right))
      (should (eq (car img) 'image))
      (should (eq (image-property img :type) 'svg))
      (should (= (image-property img :height) 18))
      (should (= (image-property img :width) 8))
      (should (eql (image-property img :scale) 1))
      (should (= (image-property img :ascent) 78))
      ;; `image_ascent' gives exactly the line's ascent above the baseline.
      (should (= (floor (* 18 (image-property img :ascent)) 100) 14))
      (should (string-search "currentColor" (image-property img :data)))
      (should (string-match-p "<path d=\"M [^\"]* A " (image-property img :data)))
      (should-not (string-search "<rect" (image-property img :data))))
    (should-not (equal (image-property left :data) (image-property right :data)))
    ;; Memoised.
    (should (eq left (neoment-faces--cap-image 'left neoment-faces-bubble-edges-nerd 8 14 4))))
  (let ((left (neoment-faces--cap-image 'left neoment-faces-bubble-edges-fallback 8 14 4))
        (right (neoment-faces--cap-image 'right neoment-faces-bubble-edges-fallback 8 14 4)))
    (should (string-search "<rect x=\"4.0\"" (image-property left :data)))
    (should (string-search "<rect x=\"0\"" (image-property right :data)))
    (should (string-search "currentColor" (image-property left :data)))
    (should-not (string-search "<path" (image-property left :data)))
    (should (= (image-property left :ascent) 78))))

(ert-deftest neoment-faces-cap-image-ascent-exact ()
  ;; Emacs computes an image's ascent as (int) (height * (pct / 100.0)).
  ;; For every line up to 100 px the cap's top and bottom are the line's:
  ;; exactly ASCENT above the baseline and DESCENT below.  Only 29 and 58
  ;; of 100 have no exact percentage: the cap is then 1 px taller, at the
  ;; top, which only makes the row 1 px taller.
  (clrhash neoment-faces--cap-images)
  (cl-flet ((check (height ascent)
              (let* ((img (neoment-faces--cap-image
                           'left neoment-faces-bubble-edges-nerd 8
                           ascent (- height ascent)))
                     (h (image-property img :height))
                     (got (truncate (* h (/ (image-property img :ascent) 100.0)))))
                (should (<= (image-property img :ascent) 100))
                (should (= (- h got) (- height ascent)))
                (if (and (= height 100) (memq ascent '(29 58)))
                    (should (= got (1+ ascent)))
                  (should (= got ascent))
                  (should (= h height))))))
    (dolist (pair '((50 . 29) (90 . 63) (100 . 29) (100 . 57) (100 . 58)))
      (check (car pair) (cdr pair)))
    (cl-loop for height from 1 to 100 do
             (cl-loop for ascent from 0 to height do (check height ascent))))
  (clrhash neoment-faces--cap-images))

(defmacro neoment-test-with-bubble-env (graphic svg &rest body)
  "Run BODY with `display-graphic-p' returning GRAPHIC and SVG support SVG."
  (declare (indent 2))
  `(cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) ,graphic))
             ((symbol-function 'image-type-available-p)
              (lambda (type) (and (eq type 'svg) ,svg)))
             ((symbol-function 'default-font-width) (lambda () 8)))
     ,@body))

(ert-deftest neoment-faces-bubble-cap-images ()
  (dolist (case (list (cons neoment-faces-bubble-edges-nerd "<path")
                      (cons neoment-faces-bubble-edges-fallback "<rect")))
    (let ((neoment--bubble-edges (car case)))
      (neoment-test-with-bubble-env t t
        (dolist (active '(nil t))
          (let* ((bubble (neoment-faces-bubble "❤️ 2" active '(14 . 4)))
                 (last (1- (length bubble)))
                 (plain (neoment-faces-bubble "❤️ 2" active)))
            (should (equal (substring-no-properties bubble)
                           (substring-no-properties plain)))
            (dolist (i (list 0 last))
              (let ((img (get-text-property i 'display bubble)))
                (should (eq (car img) 'image))
                (should (= (image-property img :height) 18))
                (should (= (image-property img :ascent) 78))
                (should (string-search (cdr case) (image-property img :data)))))
            (should-not (text-property-not-all 1 last 'display nil bubble))
            (dotimes (i (length bubble))
              (should (eq (get-text-property i 'face bubble)
                          (get-text-property i 'face plain))))))))))

(ert-deftest neoment-faces-bubble-no-cap-images ()
  (let ((neoment--bubble-edges neoment-faces-bubble-edges-nerd))
    (dolist (env '((t t nil) (nil t (14 . 4)) (t nil (14 . 4))))
      (neoment-test-with-bubble-env (nth 0 env) (nth 1 env)
        (let ((bubble (neoment-faces-bubble "x" nil (nth 2 env))))
          (should (equal (substring-no-properties bubble) "\ue0b6x\ue0b4"))
          (should-not (text-property-not-all 0 (length bubble) 'display nil bubble)))))))

(ert-deftest neoment-faces-bubble-window ()
  ;; With a window, its frame and font width are used.
  (let ((neoment--bubble-edges neoment-faces-bubble-edges-nerd)
        (window (selected-window))
        (frames nil))
    (cl-letf (((symbol-function 'display-graphic-p)
               (lambda (&optional frame) (push frame frames) t))
              ((symbol-function 'image-type-available-p) (lambda (_) t))
              ((symbol-function 'window-font-width) (lambda (&rest _) 9))
              ((symbol-function 'default-font-width) (lambda () 8)))
      (let ((img (get-text-property
                  0 'display (neoment-faces-bubble "x" nil '(14 . 4) window))))
        (should (= (image-property img :width) 9))
        (should (equal frames (list (window-frame window)))))
      ;; Without one, the selected frame and `default-font-width'.
      (setq frames nil)
      (let ((img (get-text-property
                  0 'display (neoment-faces-bubble "x" nil '(14 . 4)))))
        (should (= (image-property img :width) 8))
        (should (equal frames '(nil)))))))

;;;; Row metrics

(defmacro neoment-test-with-fonts (fonts &rest body)
  "Run BODY in a fake graphic frame.
FONTS maps a character (or the symbol `emoji' for the representative
emoji) to (ASCENT . DESCENT).  `query-font' calls are counted in
`queried'."
  (declare (indent 1))
  `(let ((queried nil)
         (fonts ,fonts))
     (clrhash neoment-faces--font-extents)
     (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
               ((symbol-function 'window-default-font-height) (lambda (&rest _) 10))
               ((symbol-function 'font-at)
                (lambda (pos &optional _window string)
                  (let ((c (aref string pos)))
                    (and (assq (if (equal string "\U0001F600") 'emoji c) fonts)
                         (intern (format "font-%s" (if (equal string "\U0001F600")
                                                       "emoji" c)))))))
               ((symbol-function 'query-font)
                (lambda (font)
                  (push font queried)
                  (let* ((name (substring (symbol-name font) 5))
                         (extents (cdr (assq (if (equal name "emoji") 'emoji
                                               (string-to-number name))
                                             fonts))))
                    (vector name nil 0 0 (car extents) (cdr extents))))))
       ,@body)))

(ert-deftest neoment-faces-row-metrics-max ()
  (neoment-test-with-fonts `((?\s . (12 . 3)) (?a . (11 . 2)) (?b . (13 . 5))
                             (emoji . (20 . 6)))
    (should (equal (neoment-faces-row-metrics "ab") '(13 . 5)))
    (should-not (memq 'font-emoji queried))
    ;; U+FE0F pulls in the emoji font.
    (should (equal (neoment-faces-row-metrics "a\uFE0F") '(20 . 6)))
    (should (memq 'font-emoji queried))
    ;; So does an emoji-script character.
    (setq queried nil)
    (clrhash neoment-faces--font-extents)
    (should (equal (neoment-faces-row-metrics "a\U0001F389") '(20 . 6)))
    (should (memq 'font-emoji queried))))

(ert-deftest neoment-faces-row-metrics-skips ()
  (neoment-test-with-fonts `((?\s . (12 . 3)) (?a . (11 . 2)) (?z . (30 . 9)))
    ;; ?x has no font: ignored.
    (should (equal (neoment-faces-row-metrics "ax") '(12 . 3)))
    ;; Characters under `display' and edge characters are not measured.
    (should (equal (neoment-faces-row-metrics
                    (concat (propertize "z" 'display "img") "a"))
                   '(12 . 3)))
    (should-not (memq 'font-122 queried))
    (let ((fonts (cons (cons (string-to-char (car neoment-faces-bubble-edges-nerd))
                             '(40 . 10))
                       fonts)))
      (should (equal (neoment-faces-row-metrics
                      (concat (car neoment-faces-bubble-edges-nerd) "a"
                              (cdr neoment-faces-bubble-edges-fallback)))
                     '(12 . 3))))))

(ert-deftest neoment-faces-row-metrics-image-bound ()
  (neoment-test-with-fonts '((?\s . (12 . 3)))
    ;; A custom image 21 px tall, centred on a 12/3 line.
    (cl-letf (((symbol-function 'window-default-font-height) (lambda (&rest _) 21)))
      (should (equal (neoment-faces-row-metrics "x") '(15 . 6))))))

(ert-deftest neoment-faces-row-metrics-not-graphic ()
  (neoment-test-with-fonts '((?\s . (12 . 3)))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
      (should-not (neoment-faces-row-metrics "a"))))
  ;; No measurable default font: nil too.
  (neoment-test-with-fonts '((?a . (11 . 2)))
    (should-not (neoment-faces-row-metrics "a"))))

(ert-deftest neoment-faces-row-metrics-faced-strings ()
  ;; `font-at' only applies face remapping (`text-scale-mode') to text
  ;; with a face, and only in the buffer that is current.
  (with-temp-buffer
    (let ((buffer (current-buffer))
          (calls nil))
      (neoment-test-with-fonts `((?\s . (12 . 3)) (?a . (11 . 2)) (emoji . (20 . 6)))
        (let ((font-at (symbol-function 'font-at)))
          (cl-letf (((symbol-function 'font-at)
                     (lambda (pos &optional window string)
                       (push (list (get-text-property pos 'face string)
                                   (current-buffer))
                             calls)
                       (funcall font-at pos window string))))
            ;; WINDOW nil: the current buffer, the one being rendered.
            (should (equal (neoment-faces-row-metrics "a\uFE0F") '(20 . 6)))
            (should (= (length calls) 4))
            (dolist (call calls)
              (should (car call))
              (should (eq (cadr call) buffer)))
            (should (member (list 'default buffer) calls))
            (should (member (list 'neoment-bubble-content buffer) calls))
            ;; With a window, its buffer is current while measuring.
            (setq calls nil)
            (clrhash neoment-faces--font-extents)
            (with-temp-buffer
              (neoment-faces-row-metrics "a" (selected-window) 'bold))
            (should calls)
            (dolist (call calls)
              (should (car call))
              (should (eq (cadr call) (window-buffer (selected-window)))))
            (should (member (list 'bold (window-buffer (selected-window))) calls))))))))

(ert-deftest neoment-faces-row-metrics-cache ()
  (neoment-test-with-fonts '((?\s . (12 . 3)) (?a . (11 . 2)))
    (neoment-faces-row-metrics "a")
    (should (gethash 'font-97 neoment-faces--font-extents))
    (setq queried nil)
    (neoment-faces-row-metrics "a")
    (should-not queried)
    (neoment-faces--update)
    (should (= (hash-table-count neoment-faces--font-extents) 0))))

;;;; Icons

(defmacro neoment-test-with-icon-env (graphic displayable &rest body)
  "Run BODY with GRAPHIC frame and DISPLAYABLE glyph stubs, fresh cache."
  (declare (indent 2))
  `(cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) ,graphic))
             ((symbol-function 'char-displayable-p) (lambda (&rest _) ,displayable)))
     (neoment-icon--clear-cache)
     (unwind-protect (progn ,@body) (neoment-icon--clear-cache))))

(ert-deftest neoment-plain-icons-cover-defaults ()
  (should (equal (sort (mapcar #'car neoment-plain-icons) #'string<)
                 (sort (mapcar #'car neoment-default-icons) #'string<)))
  (dolist (cell neoment-plain-icons)
    (should (= (string-width (cdr cell)) 1))))

(ert-deftest neoment-icon-plain-fallback ()
  (neoment-test-with-icon-env t nil
    (should (equal (neoment-icon 'room) "#"))
    (let ((neoment-icons '((room . "\U000F9999"))))
      (should (equal (neoment-icon 'room) "\U000F9999")))
    (let ((neoment-icons neoment-plain-icons))
      (should (equal (neoment-icon 'room) "#"))))
  (neoment-test-with-icon-env t t
    (should (equal (neoment-icon 'room) "\U000F0BA7")))
  (neoment-test-with-icon-env nil nil
    (should (equal (neoment-icon 'room) "\U000F0BA7"))
    (let ((neoment-icons neoment-plain-icons))
      (should (equal (neoment-icon 'room) "#")))))

(ert-deftest neoment-faces-update-clears-icon-cache ()
  (puthash ?x t neoment-icon--displayable)
  (neoment-faces--update)
  (should (zerop (hash-table-count neoment-icon--displayable))))

(ert-deftest neoment-faces-setup-icon-font-routes-pua ()
  (let ((calls nil) (neoment-icon--font-applied nil)
        (neoment-icon-font-family "Test Font"))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'find-font) (lambda (&rest _) t))
              ((symbol-function 'set-fontset-font)
               (lambda (&rest args) (push args calls))))
      (neoment-faces-setup-icon-font)
      (should (cl-find-if (lambda (c) (and (eq (nth 1 c) #xF0BA7)
                                           (eq (nth 4 c) 'append)))
                          calls))
      (should (cl-find-if (lambda (c) (eq (nth 1 c) #xE0B6)) calls))
      (should-not (cl-find-if (lambda (c) (eq (nth 1 c) ?▶)) calls))
      (let ((n (length calls)))
        (neoment-faces-setup-icon-font)
        (should (= n (length calls)))))))

(ert-deftest neoment-faces-setup-icon-font-skips ()
  (dolist (case '((nil t t) ("Test Font" nil t) ("Test Font" t nil)))
    (let ((calls nil) (neoment-icon--font-applied nil)
          (neoment-icon-font-family (nth 0 case)))
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) (nth 1 case)))
                ((symbol-function 'find-font) (lambda (&rest _) (nth 2 case)))
                ((symbol-function 'set-fontset-font)
                 (lambda (&rest args) (push args calls))))
        (neoment-faces-setup-icon-font)
        (should-not calls)))))

(ert-deftest neoment-faces-bubble-edges-sets-up-font ()
  (let ((called nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'char-displayable-p) (lambda (&rest _) t))
              ((symbol-function 'neoment-faces-setup-icon-font)
               (lambda () (setq called t))))
      (neoment-faces-bubble-edges)
      (should called))))

;;;; JSON

(ert-deftest neoment-json-false-versus-empty-array ()
  (let ((json (neoment-json-encode '((a . :false) (b . []) ("c" . t)))))
    (should (equal json "{\"a\":false,\"b\":[],\"c\":true}"))
    (let ((back (neoment-json-decode json)))
      (should (eq (alist-get 'a back) :false))
      (should (null (alist-get 'b back)))
      (should (eq (alist-get 'c back) t)))))

(defun neoment-test-json-round-trip (json)
  "Return JSON decoded and encoded again."
  (neoment-json-encode (neoment-json-decode json)))

(ert-deftest neoment-json-encode-decoded-array-of-objects ()
  (let ((json "{\"c\":{\"m.url_previews\":[{\"matched_url\":\"https://t.me/iv?rhash=x&url=y\"}]}}"))
    (should (equal (neoment-test-json-round-trip json) json))))

(ert-deftest neoment-json-encode-decoded-arrays-of-scalars ()
  (dolist (json '("[\"@a:s\",\"@b:s\"]" "[1,2]" "[true,false]"
                  "{\"user_ids\":[\"@a:s\",\"@b:s\"],\"n\":[1,2],\"b\":[true,false]}"))
    (should (equal (neoment-test-json-round-trip json) json))))

(ert-deftest neoment-json-encode-decoded-nested-arrays ()
  (let ((json "{\"a\":[{\"b\":[{\"c\":1},{\"c\":2}],\"d\":\"x\"},{\"b\":[{\"e\":[\"y\",\"z\"]}]}]}"))
    (should (equal (neoment-test-json-round-trip json) json))))

(ert-deftest neoment-json-encode-hand-built-input-unchanged ()
  (should (equal (neoment-json-encode '(("Work" . t) ("Home" . :false) (open . t)))
                 "{\"Work\":true,\"Home\":false,\"open\":true}"))
  (should (equal (neoment-json-encode
                  `((actions . ["notify"])
                    (conditions . [((kind . "event_match") (key . "room_id")
                                    (pattern . "!r:s"))])))
                 (concat "{\"actions\":[\"notify\"],\"conditions\":[{\"kind\":\"event_match\","
                         "\"key\":\"room_id\",\"pattern\":\"!r:s\"}]}"))))

(ert-deftest neoment-json-encode-decoded-empty-objects-in-arrays ()
  (should (equal (neoment-test-json-round-trip "{\"a\":[{},{\"b\":1}]}")
                 "{\"a\":[{},{\"b\":1}]}"))
  ;; null inside an array decodes to nil, which encodes as the empty object.
  (should (equal (neoment-test-json-round-trip "{\"a\":[null]}")
                 "{\"a\":[{}]}")))

(ert-deftest neoment-json-encode-decoded-nil-key ()
  ;; The key "nil" decodes to the symbol nil.
  (should (equal (neoment-test-json-round-trip "{\"nil\":1}") "{\"nil\":1}"))
  (should (equal (neoment-test-json-round-trip "{\"a\":{\"nil\":\"x\",\"b\":2}}")
                 "{\"a\":{\"nil\":\"x\",\"b\":2}}")))

(ert-deftest neoment-json-encode-array-of-arrays-ambiguity ()
  ;; Documented limitation (design.md Decision 3): an array of arrays that
  ;; start with a string looks like an alist and becomes an object.
  (should (equal (neoment-test-json-round-trip "{\"x\":[[\"a\",\"b\"]]}")
                 "{\"x\":{\"a\":[\"b\"]}}"))
  (should (equal (neoment-test-json-round-trip "[[null,1]]") "{\"nil\":[1]}")))

(ert-deftest neoment-json-encode-improper-list-errors ()
  (dolist (object '((1 2 . 3) ((a . 1) . 2) ((a . (1 . 2)))))
    (let ((err (should-error (neoment-json-encode object) :type 'error)))
      (should (string-prefix-p "Cannot encode" (cadr err))))))

;;;; HTTP

(defmacro neoment-test-with-plz (responder &rest body)
  "Run BODY with `plz' replaced by RESPONDER.
RESPONDER gets the plz keyword arguments and returns (then VALUE) or
\(else PLZ-ERROR)."
  (declare (indent 1))
  `(let ((plz-calls nil)
         (neoment-http-backend 'plz))
     (cl-letf (((symbol-function 'plz)
                (lambda (method url &rest args)
                  (push (append (list :method method :url url) args) plz-calls)
                  (pcase (funcall ,responder args)
                    (`(then ,v) (funcall (plist-get args :then) v))
                    (`(else ,e) (funcall (plist-get args :else) e)))
                  'proc)))
       ,@body)))

(ert-deftest neoment-http-success-json ()
  (let (result)
    (neoment-test-with-plz (lambda (_) '(then "{\"x\":1}"))
      (neoment-http-request :url "https://h/a" :query '((b . "c d"))
                            :json '((k . "v"))
                            :callback (lambda (r) (setq result r)))
      (should (equal result '(:ok ((x . 1)))))
      (let ((call (car plz-calls)))
        (should (equal (plist-get call :url) "https://h/a?b=c%20d"))
        (should (equal (plist-get call :body) "{\"k\":\"v\"}"))
        (should (plist-get call :noquery))
        (should (equal (cdr (assoc "Content-Type" (plist-get call :headers)))
                       "application/json"))))))

(ert-deftest neoment-http-form-body ()
  (neoment-test-with-plz (lambda (_) '(then "{}"))
    (neoment-http-request :method 'post :url "https://h/t"
                          :form '((grant_type . "device_code") (scope . "a b")))
    (should (equal (plist-get (car plz-calls) :body)
                   "grant_type=device_code&scope=a%20b"))))

(ert-deftest neoment-http-matrix-error ()
  (let (result)
    (neoment-test-with-plz
        (lambda (_)
          `(else ,(make-plz-error
                   :response (make-plz-response
                              :status 401
                              :body "{\"errcode\":\"M_UNKNOWN_TOKEN\",\"error\":\"Bad\",\"soft_logout\":true}"))))
      (neoment-http-request :url "https://h/a" :callback (lambda (r) (setq result r))))
    (let ((err (plist-get result :error)))
      (should (= (plist-get err :status) 401))
      (should (equal (plist-get err :errcode) "M_UNKNOWN_TOKEN"))
      (should (equal (plist-get err :error) "Bad"))
      (should (eq (plist-get err :soft-logout) t))
      (should-not (neoment-http-transient-p err)))))

(ert-deftest neoment-http-network-failure ()
  (let (result)
    (neoment-test-with-plz
        (lambda (_) `(else ,(make-plz-error :curl-error '(28 . "Timeout"))))
      (neoment-http-request :url "https://h/a" :callback (lambda (r) (setq result r))))
    (let ((err (plist-get result :error)))
      (should (null (plist-get err :status)))
      (should (equal (neoment-http-error-message err) "Timeout"))
      (should (neoment-http-transient-p err))))
  (should (neoment-http-transient-p '(:status 503)))
  (should (neoment-http-transient-p '(:status 429)))
  (should (neoment-http-transient-p '(:status 408)))
  (should-not (neoment-http-transient-p '(:status 400))))

;;;; Authenticated requests

(ert-deftest neoment-api-authorization-only-for-homeserver ()
  (neoment-test-new-client)
  (let ((neoment-http-ensure-token-function nil))
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-api-request 'get "/_matrix/client/v3/sync")
      (neoment-api-request 'get "https://other.example/x")
      (neoment-api-request 'get "https://hs.example.evil/x")
      (let ((h1 (plist-get (nth 0 neoment-test--requests) :headers))
            (h2 (plist-get (nth 1 neoment-test--requests) :headers))
            (h3 (plist-get (nth 2 neoment-test--requests) :headers)))
        (should (equal (cdr (assoc "Authorization" h1)) "Bearer TOKEN"))
        (should-not (assoc "Authorization" h2))
        (should-not (assoc "Authorization" h3)))
      (dolist (url (neoment-test-request-urls))
        (should-not (string-search "TOKEN" url))))))

(ert-deftest neoment-api-stale-response-dropped ()
  (neoment-test-new-client)
  (let ((neoment-http-ensure-token-function nil)
        (pending nil)
        (called nil))
    (neoment-test-with-http (lambda (args) (setq pending args) 'pending)
      (neoment-api-request 'get "/_matrix/client/v3/sync"
                           :callback (lambda (_) (setq called t)))
      ;; The user logs out and in again.
      (neoment-test-new-client)
      (funcall (plist-get pending :callback) '(:ok ((next_batch . "x"))))
      (should-not called))))

;;;; Storage

(ert-deftest neoment-storage-data-file-mode ()
  (neoment-test-with-temp-dir
    (neoment-storage-write-json (neoment-storage-session-file)
                                '((access_token . "x")))
    (should (file-exists-p (neoment-storage-session-file)))
    (should (= (file-modes (neoment-storage-session-file)) #o600))
    (should (string-prefix-p user-emacs-directory (neoment-storage-session-file)))
    (should (equal (neoment-storage-read-json (neoment-storage-session-file))
                   '((access_token . "x"))))))

(ert-deftest neoment-storage-round-trip ()
  (neoment-test-with-temp-dir
    (neoment-storage-write-json (neoment-storage-cache-file)
                                '((a . :false) (b . [1 2]) (c . "ü")))
    (should (equal (neoment-storage-read-json (neoment-storage-cache-file))
                   '((a . :false) (b 1 2) (c . "ü"))))
    (should (file-directory-p (neoment-storage-media-dir)))
    (should (string-prefix-p (neoment-storage-cache-dir) (neoment-storage-media-dir)))))

(ert-deftest neoment-storage-ui-state-round-trip ()
  (neoment-test-with-temp-dir
    (neoment-storage-save-ui-state '(("People" . t) ("Rooms")) '(("!s:x" . t)))
    (should (equal (neoment-storage-load-ui-state)
                   '(:sections (("People" . t) ("Rooms")) :spaces (("!s:x" . t)))))))

(ert-deftest neoment-storage-oauth-clients ()
  (neoment-test-with-temp-dir
    (should-not (neoment-storage-oauth-client-id "https://auth/"))
    (neoment-storage-set-oauth-client-id "https://auth/" "abc")
    (neoment-storage-set-oauth-client-id "https://other/" "def")
    (should (equal (neoment-storage-oauth-client-id "https://auth/") "abc"))
    (neoment-storage-set-oauth-client-id "https://auth/" nil)
    (should-not (neoment-storage-oauth-client-id "https://auth/"))
    (should (equal (neoment-storage-oauth-client-id "https://other/") "def"))))

;;;; Private storage modes

(defmacro neoment-storage-test-private (&rest body)
  "Run BODY with a temporary data directory and a client, on Unix only."
  (declare (indent 0))
  `(progn
     (skip-unless (not (memq system-type '(windows-nt ms-dos))))
     (neoment-test-with-temp-dir
       (let ((neoment-save-session t)
             (neoment--client nil))
         (neoment-test-new-client)
         ,@body))))

(defun neoment-storage-test-mode (file)
  "Return the permission bits of FILE."
  (logand #o777 (file-modes file)))

(ert-deftest neoment-storage-private-files ()
  (neoment-storage-test-private
    (neoment-storage-save-session)
    (should (= (neoment-storage-test-mode (neoment-storage-session-file)) #o600))
    (should (= (neoment-storage-test-mode (neoment-storage-cache-file)) #o600))
    (neoment-storage-save-ui-state '(("People" . t)) nil)
    (should (= (neoment-storage-test-mode (neoment-storage-ui-state-file)) #o600))
    (neoment-storage-set-oauth-client-id "https://auth/" "abc")
    (should (= (neoment-storage-test-mode (neoment-storage-oauth-clients-file))
               #o600))))

(ert-deftest neoment-storage-private-files-tightened ()
  (neoment-storage-test-private
    (make-directory (neoment-storage-cache-dir) t)
    (write-region "{}" nil (neoment-storage-cache-file) nil 'silent)
    (set-file-modes (neoment-storage-cache-file) #o644)
    (neoment-storage-save-session)
    (should (= (neoment-storage-test-mode (neoment-storage-cache-file)) #o600))
    (should (neoment-storage-read-json (neoment-storage-cache-file)))))

;; The existing file is tightened before it is written, so the new
;; content is never readable by others, even briefly.
(ert-deftest neoment-storage-private-file-tightened-before-write ()
  (neoment-storage-test-private
    (let ((file (neoment-storage-cache-file))
          (modes nil))
      (make-directory (neoment-storage-cache-dir) t)
      (write-region "{}" nil file nil 'silent)
      (set-file-modes file #o644)
      (cl-letf* ((orig (symbol-function 'write-region))
                 ((symbol-function 'write-region)
                  (lambda (start end filename &rest args)
                    (when (equal (expand-file-name filename) file)
                      (push (neoment-storage-test-mode filename) modes))
                    (apply orig start end filename args))))
        (neoment-storage-write-json file '((a . 1))))
      (should (equal modes '(#o600))))))

;; A DIR that is a symbolic link into `neoment-storage-dir' must not
;; make the walk climb the link's own parents.
(ert-deftest neoment-storage-private-dir-symlink ()
  (neoment-storage-test-private
    (let* ((outside (file-name-as-directory
                     (make-temp-file "neoment-test-outside" t)))
           (dir (expand-file-name "x/m" outside))
           (top (directory-file-name (neoment-storage-dir)))
           (changed nil))
      (unwind-protect
          (progn
            (make-directory (neoment-storage-cache-dir) t)
            (make-directory (expand-file-name "x" outside))
            (condition-case nil
                (make-symbolic-link (directory-file-name
                                     (neoment-storage-cache-dir))
                                    dir)
              (error (ert-skip "Symbolic links are not supported")))
            (cl-letf (((symbol-function 'set-file-modes)
                       (lambda (file &rest _)
                         (push (directory-file-name (expand-file-name file))
                               changed))))
              (neoment-storage--ensure-private-dir dir))
            (should changed)
            (dolist (file changed)
              (should (or (equal file dir)
                          (equal file top)
                          (string-prefix-p (file-name-as-directory top)
                                           file)))))
        (delete-directory outside t)))))

(ert-deftest neoment-storage-private-dirs ()
  (neoment-storage-test-private
    (set-file-modes user-emacs-directory #o755)
    (neoment-storage-save-session)
    (should (= (neoment-storage-test-mode (neoment-storage-dir)) #o700))
    (should (= (neoment-storage-test-mode (neoment-storage-cache-dir)) #o700))
    (should (= (neoment-storage-test-mode user-emacs-directory) #o755)))
  ;; Directories from an older version are tightened.
  (neoment-storage-test-private
    (set-file-modes user-emacs-directory #o755)
    (make-directory (neoment-storage-cache-dir) t)
    (set-file-modes (neoment-storage-dir) #o755)
    (set-file-modes (neoment-storage-cache-dir) #o755)
    (neoment-storage-save-session)
    (should (= (neoment-storage-test-mode (neoment-storage-dir)) #o700))
    (should (= (neoment-storage-test-mode (neoment-storage-cache-dir)) #o700))
    (should (= (neoment-storage-test-mode user-emacs-directory) #o755))))

(ert-deftest neoment-storage-private-media-dir ()
  (neoment-storage-test-private
    (set-file-modes user-emacs-directory #o755)
    (make-directory (neoment-storage-cache-dir) t)
    (set-file-modes (neoment-storage-dir) #o755)
    (set-file-modes (neoment-storage-cache-dir) #o755)
    (let ((dir (neoment-storage-media-dir)))
      (should (file-directory-p dir))
      (should (= (neoment-storage-test-mode dir) #o700)))
    (should (= (neoment-storage-test-mode (neoment-storage-dir)) #o700))
    (should (= (neoment-storage-test-mode (neoment-storage-cache-dir)) #o700))
    (should (= (neoment-storage-test-mode user-emacs-directory) #o755))))

(ert-deftest neoment-storage-private-mode-error-ignored ()
  (neoment-test-with-temp-dir
    (let ((neoment-save-session t)
          (neoment--client nil))
      (neoment-test-new-client)
      (cl-letf (((symbol-function 'set-file-modes)
                 (lambda (file &rest _)
                   (signal 'file-error (list "Operation not permitted" file)))))
        (should (neoment-storage-save-session)))
      (should (file-exists-p (neoment-storage-cache-file)))
      (should (neoment-storage-read-json (neoment-storage-cache-file)))
      (should (neoment-storage-read-json (neoment-storage-session-file))))))

(provide 'neoment-foundation-test)
;;; neoment-foundation-test.el ends here
