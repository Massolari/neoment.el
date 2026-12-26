;;; neoment-room-test.el --- Tests for the room buffer  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 5 of the port: the timeline renderer, the room mode, stable
;; re-rendering, history, read marking and coalesced rendering.

;;; Code:

(require 'test-helper)
(require 'neoment-room)
(require 'neoment-media)
(require 'neoment-permalink)

(defmacro neoment-room-test (&rest body)
  "Run BODY with a fresh client, tracked room `room' (!r:s) and no network."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-room-time-zone "UTC0")
             (neoment-icons neoment-default-icons)
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
             (neoment-client-room-changed-functions nil)
             (neoment-gap--in-flight nil))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (clrhash neoment-room--style-cache)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-encryption room) 'unencrypted)
           (setf (neoment-room-name room) "dev")
           (neoment-room-set-tracked room t)
           (dolist (u '(("@alice:s" . "Alice") ("@bob:s" . "Bob") ("@carol:s" . "Carol")
                        ("@dave:s" . "Dave") ("@me:s" . "Me")))
             (neoment-test-set-member-name "!r:s" (car u) (cdr u)))
           (neoment-test-with-http (lambda (_) 'pending)
             ,@body))))))

(defun neoment-room-test-ts (h m s &optional day)
  "Return the ms timestamp of 2026-11-DAY (default 23) H:M:S UTC."
  (* 1000 (truncate (float-time (encode-time (list s m h (or day 23) 11 2026 nil nil 0))))))

(defun neoment-room-test-msg (room id sender content ts &rest props)
  "Add a message ID from SENDER with CONTENT at TS to ROOM, with PROPS."
  (let ((m (apply #'neoment-message--create :id id :sender sender :content content
                  :timestamp ts props)))
    (puthash id m (neoment-room-messages room))
    m))

(defun neoment-room-test-displayed (room-id &optional thread)
  "Return the rendered lines of ROOM-ID (THREAD) as a window shows them."
  (mapcar #'neoment-test-display
          (split-string (neoment-room-render room-id thread) "\n")))

(defun neoment-room-test-bubble (text)
  "Return TEXT between the Nerd Font bubble edges."
  (concat "" text ""))

(defun neoment-room-test-plain (room-id &optional thread)
  "Return the rendered text of ROOM-ID (THREAD) without properties."
  (substring-no-properties (neoment-room-render room-id thread)))

;;;; 5.1 Renderer

(ert-deftest neoment-room-render-example ()
  (neoment-room-test
    (let ((alice (neoment-room-test-msg room "$a" "@alice:s"
                                        "Bom dia! Alguém viu o **release**?\nsegunda linha da mesma mensagem"
                                        (neoment-room-test-ts 9 12 44)
                                        :thread-replies-count 3
                                        :reactions '(("👍" ("$r1" . "@bob:s") ("$r2" . "@me:s"))
                                                     ("❤️" ("$r3" . "@bob:s"))))))
      (neoment-room-test-msg room "$b" "@bob:s" "Vi sim, saiu ontem" (neoment-room-test-ts 9 13 2)
                             :replying-to (copy-neoment-message alice)
                             :edit-data '(:id "$b" :timestamp 2))
      (neoment-room-test-msg room "$j" "@carol:s" "Membership: Carol joined the room"
                             (neoment-room-test-ts 9 13 3) :is-state t)
      (neoment-room-test-msg room "$c" "@carol:s" "legenda da imagem" (neoment-room-test-ts 9 20 11)
                             :attachment '(:type image :filename "print.png" :mimetype "image/png"))
      (neoment-room-test-msg room "$d" "@bob:s" "[Redacted]" (neoment-room-test-ts 9 31 0)
                             :was-redacted t)
      (neoment-room-test-msg room "$e" "@dave:s" "ok" (neoment-room-test-ts 9 32 0))
      (neoment-room-test-msg room "$t" "@bob:s" "thread reply" (neoment-room-test-ts 9 15 0)
                             :thread-root-id "$a")
      (setf (neoment-room-fully-read room) "$c"
            (neoment-room-typing room) '("@alice:s" "@dave:s"))
      (should
       (equal (neoment-room-test-displayed "!r:s")
              (list (concat (make-string 17 ?─) " Monday November 23, 2026 " (make-string 17 ?─))
                    "09:12:44               Alice Bom dia! Alguém viu o **release**?"
                    "segunda linha da mesma mensagem"
                    (concat (neoment-room-test-bubble "👍 2") (neoment-room-test-bubble "❤️"))
                    (neoment-room-test-bubble "↳ 3 replies")
                    "09:13:02                 Bob ┃ Alice:"
                    "┃ Bom dia! Alguém viu o **release**?"
                    "┃ segunda linha da mesma mensagem"
                    "Vi sim, saiu ontem (edited)"
                    "Membership: Carol joined the room"
                    (concat "09:20:11               Carol "
                            (neoment-room-test-bubble (concat (neoment-icon 'image) "  Image: print.png")))
                    "legenda da imagem"
                    (substring-no-properties (neoment-room--unread-marker))
                    "09:31:00                 Bob [Redacted]"
                    "09:32:00                Dave ok"
                    "Typing: Alice, Dave")))
      ;; The thread buffer shows the root and its reply only.
      (let ((thread (neoment-room-test-plain "!r:s" "$a")))
        (should (string-search "thread reply" thread))
        (should-not (string-search "replies" thread))
        (should-not (string-search "Vi sim" thread))))))

(ert-deftest neoment-room-render-properties ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi [Me](https://matrix.to/#/@me:s) [Bob](https://matrix.to/#/@bob:s) [img: :party:](mxc://s/p) [img: x](https://evil/x)"
                           (neoment-room-test-ts 9 0 0)
                           :reactions '(("👍" ("$r" . "@me:s")) ("🎉" ("$r2" . "@bob:s"))))
    (neoment-room-test-msg room "$s" "@carol:s" "Membership: Carol joined the room"
                           (neoment-room-test-ts 9 1 0) :is-state t)
    (let ((text (neoment-room-render "!r:s")))
      (cl-flet ((face-at (s) (ensure-list (get-text-property (string-search s text) 'face text))))
        (should (memq 'neoment-mention-user (face-at "Me](")))
        (should (memq 'neoment-mention (face-at "Bob](")))
        (should (memq 'neoment-emoticon (face-at "img: :party:](")))
        (should-not (memq 'neoment-emoticon (face-at "img: x](")))
        (should (memq 'neoment-comment (face-at "Membership")))
        (should (memq 'neoment-bubble-active-content (face-at "👍")))
        (should (memq 'neoment-bubble-content (face-at "🎉"))))
      ;; Time and sender are margin text on a decoration anchor.
      (let* ((anchor (1- (string-search "hi" text)))
             (margin (neoment-test-margin (substring text anchor))))
        (should (get-text-property anchor 'neoment-decoration text))
        (should (string-prefix-p "09:00:00 " margin))
        (should-not (string-search "09:00:00" (substring-no-properties text)))
        (should (memq 'neoment-user-1
                      (ensure-list (get-text-property (string-search "Alice" margin)
                                                      'face margin)))))
      (should-not (get-text-property (string-search "hi" text) 'neoment-decoration text))
      (should (equal (get-text-property (string-search "hi" text) 'neoment-message text) "$a"))
      (should (equal (get-text-property (string-search "👍" text) 'neoment-reaction text)
                     '(:key "👍" :senders ("@me:s"))))
      ;; No line carries a wrap prefix.
      (should-not (text-property-not-all 0 (length text) 'wrap-prefix nil text)))))

(ert-deftest neoment-room-reaction-label-rules ()
  (let ((neoment-icons neoment-default-icons))
    (should (equal (neoment-room--reaction-label "👍" nil) "👍"))
    (should (equal (neoment-room--reaction-label "custom" '(("custom" . "x"))) "custom"))
    (should (equal (neoment-room--reaction-label "mxc://s/a" '(("mxc://s/a" . "party")))
                   ":party:"))
    (should (equal (neoment-room--reaction-label "mxc://s/a" '(("mxc://s/a" . ":party:")))
                   ":party:"))
    (should (equal (neoment-room--reaction-label
                    "mxc://s/a" '(("mxc://s/a" . "this_is_a_very_long_emote_name")))
                   (concat (substring ":this_is_a_very_long_emote_name:" 0 23) "…")))
    (should (= (length (neoment-room--reaction-label
                        "mxc://s/a" '(("mxc://s/a" . "this_is_a_very_long_emote_name"))))
               24))
    (should (equal (neoment-room--reaction-label "mxc://s/a" nil) (neoment-icon 'image)))))

(ert-deftest neoment-room-render-custom-reaction-label ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0)
                           :reactions '(("mxc://matrix.org/rWyM" ("$r1" . "@bob:s") ("$r2" . "@carol:s"))
                                        ("mxc://s/b" ("$r3" . "@bob:s") ("$r4" . "@carol:s")
                                         ("$r5" . "@dave:s"))
                                        ("👍" ("$r6" . "@bob:s")))
                           :reaction-shortcodes '(("mxc://matrix.org/rWyM" . ":fire_cat:")))
    (let* ((text (neoment-room-render "!r:s"))
           (plain (substring-no-properties text)))
      (should (string-search
               (concat (neoment-room-test-bubble ":fire_cat: 2")
                       (neoment-room-test-bubble (concat (neoment-icon 'image) " 3"))
                       (neoment-room-test-bubble "👍"))
               plain))
      (should-not (string-search "mxc://" plain))
      (should-not (string-search "rWyM" plain))
      ;; The image property covers the label, not the count.
      (let ((start (string-search ":fire_cat:" text)))
        (should (equal (get-text-property start 'neoment-reaction-image text)
                       "mxc://matrix.org/rWyM"))
        (should (equal (next-single-property-change start 'neoment-reaction-image text)
                       (+ start (length ":fire_cat:"))))
        (should (equal (get-text-property start 'neoment-reaction text)
                       '(:key "mxc://matrix.org/rWyM" :senders ("@bob:s" "@carol:s")
                              :shortcode ":fire_cat:")))
        ;; The count is still part of the bubble.
        (should (get-text-property (+ start (length ":fire_cat: ")) 'neoment-reaction text)))
      (let ((icon (string-search (concat (neoment-icon 'image) " 3") text)))
        (should (equal (get-text-property icon 'neoment-reaction-image text) "mxc://s/b"))
        (should-not (plist-member (get-text-property icon 'neoment-reaction text) :shortcode)))
      (should-not (get-text-property (string-search "👍" text) 'neoment-reaction-image text)))))

(ert-deftest neoment-room-reaction-line-cap-images ()
  (neoment-room-test
    (let* ((msg (neoment-room-test-msg
                 room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0)
                 :reactions '(("❤️" ("$r1" . "@me:s"))
                              ("mxc://s/p" ("$r2" . "@bob:s") ("$r3" . "@carol:s")))
                 :reaction-shortcodes '(("mxc://s/p" . ":party:"))))
           (plain-line (neoment-room--reaction-line msg))
           (measured nil)
           (line (cl-letf (((symbol-function 'neoment-faces-row-metrics)
                            (lambda (string &optional _window)
                              (setq measured (substring-no-properties string))
                              '(14 . 4)))
                           ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                           ((symbol-function 'image-type-available-p)
                            (lambda (type) (eq type 'svg)))
                           ((symbol-function 'default-font-width) (lambda () 8)))
                   (neoment-room--reaction-line msg))))
      ;; The whole line is measured once, without the edges.
      (should (equal measured "❤️:party: 2"))
      ;; Same text and keymap/reaction properties as without metrics.
      (should (equal (substring-no-properties line)
                     (substring-no-properties plain-line)))
      (dotimes (i (length line))
        (dolist (prop '(face keymap neoment-reaction neoment-decoration
                             front-sticky rear-nonsticky neoment-reaction-image))
          (should (equal (get-text-property i prop line)
                         (get-text-property i prop plain-line)))))
      ;; Four edge characters carry cap images of one height and ascent:
      ;; the active ❤️ bubble and the inactive :party: one.
      (let* ((edges (list 0 (1- (length (neoment-room-test-bubble "❤️")))
                          (length (neoment-room-test-bubble "❤️"))
                          (1- (length line))))
             (images (mapcar (lambda (i) (get-text-property i 'display line)) edges)))
        (should (eq (get-text-property 0 'face line) 'neoment-bubble-active-border))
        (should (eq (get-text-property (nth 2 edges) 'face line) 'neoment-bubble-border))
        (dolist (img images)
          (should (eq (car img) 'image))
          (should (= (image-property img :height) 18))
          (should (= (image-property img :ascent) 78)))
        (should (= (length (seq-filter (lambda (i) (get-text-property i 'display line))
                                       (number-sequence 0 (1- (length line)))))
                   4)))
      ;; Without metrics (a terminal), no display property at all.
      (should-not (text-property-not-all 0 (length plain-line) 'display nil plain-line)))))

(defvar neoment-room-test-measured nil
  "Strings measured inside `neoment-room-test-with-caps'.")

(defvar neoment-room-test-measured-faces nil
  "Faces the strings in `neoment-room-test-measured' were measured in.")

(defmacro neoment-room-test-with-caps (metrics &rest body)
  "Run BODY in a stubbed graphic frame with SVG, measuring rows as METRICS.
The strings measured by `neoment-faces-row-metrics' are pushed onto
`neoment-room-test-measured', newest first."
  (declare (indent 1))
  `(let ((neoment-room-test-measured nil)
         (neoment-room-test-measured-faces nil))
     (cl-letf (((symbol-function 'neoment-faces-row-metrics)
                (lambda (string &optional _window face)
                  (push (substring-no-properties string) neoment-room-test-measured)
                  (push face neoment-room-test-measured-faces)
                  ,metrics))
               ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
               ((symbol-function 'image-type-available-p)
                (lambda (type) (eq type 'svg)))
               ((symbol-function 'default-font-width) (lambda () 8)))
       ,@body)))

(defun neoment-room-test-cap-p (string pos)
  "Return non-nil when POS of STRING carries an SVG cap image 18 px tall."
  (let ((img (get-text-property pos 'display string)))
    (and (eq (car-safe img) 'image)
         (eq (image-property img :type) 'svg)
         (= (image-property img :height) 18))))

(defun neoment-room-test-capped-p (bubble)
  "Return non-nil when BUBBLE has cap images on both edges and nowhere else."
  (and (neoment-room-test-cap-p bubble 0)
       (neoment-room-test-cap-p bubble (1- (length bubble)))
       (not (text-property-not-all 1 (1- (length bubble)) 'display nil bubble))))

(ert-deftest neoment-room-bubble-cap-images ()
  (neoment-room-test
    (let ((content "  Audio: f │ 00:12 │ 12.00 KB"))
      (neoment-room-test-with-caps '(14 . 4)
        (let ((bubble (neoment-faces-measured-bubble content)))
          ;; CONTENT is measured without the edges.
          (should (equal neoment-room-test-measured (list content)))
          (should (neoment-room-test-capped-p bubble))
          (should (equal (substring-no-properties bubble)
                         (substring-no-properties (neoment-faces-bubble content))))
          (should (eq (get-text-property 0 'face bubble) 'neoment-bubble-border))
          (should (eq (get-text-property 1 'face bubble) 'neoment-bubble-content)))
        ;; The content is measured in the bubble's content face.
        (should (equal neoment-room-test-measured-faces '(neoment-bubble-content)))
        (should (eq (get-text-property 0 'face (neoment-faces-measured-bubble content t))
                    'neoment-bubble-active-border))
        (should (eq (car neoment-room-test-measured-faces)
                    'neoment-bubble-active-content)))
      ;; EXTRA, text on the same row, is measured but not returned.
      (neoment-room-test-with-caps '(14 . 4)
        (let ((bubble (neoment-faces-measured-bubble content nil "09:00:00 Alice 🌸 ")))
          (should (equal neoment-room-test-measured
                         (list (concat content "09:00:00 Alice 🌸 "))))
          (should (equal (substring-no-properties bubble)
                         (substring-no-properties (neoment-faces-bubble content))))))
      ;; Without metrics (a terminal), no display property.
      (neoment-room-test-with-caps nil
        (let ((bubble (neoment-faces-measured-bubble content)))
          (should-not (text-property-not-all 0 (length bubble) 'display nil bubble))))
      ;; Metrics but no SVG support: no display property either.
      (neoment-room-test-with-caps '(14 . 4)
        (cl-letf (((symbol-function 'image-type-available-p) #'ignore))
          (let ((bubble (neoment-faces-measured-bubble content)))
            (should neoment-room-test-measured)
            (should-not (text-property-not-all 0 (length bubble) 'display nil bubble))))))))

(ert-deftest neoment-room-attachment-bubble-measures-margin ()
  (neoment-room-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "Alice 🌸")
    (let* ((msg (neoment-room-test-msg
                 room "$a" "@alice:s" "f" (neoment-room-test-ts 9 0 0)
                 :attachment '(:type audio :filename "f" :duration 12000 :size 12288)))
           (margin (substring-no-properties (neoment-room--margin-string room msg)))
           (text (concat (neoment-icon 'audio) "  Audio: f │ 00:12 │ 12.00 KB")))
      (should (string-search "Alice 🌸" margin))
      (neoment-room-test-with-caps '(14 . 4)
        (let ((first (car (car (neoment-room--message-lines room msg nil)))))
          ;; The bubble is measured with the margin text on its row.
          (should (equal neoment-room-test-measured (list (concat text margin))))
          (should (neoment-room-test-cap-p first (1- (length first))))))
      ;; Under a reply quote the bubble is not on the first row.
      (let ((reply (neoment-room-test-msg
                    room "$b" "@alice:s" "f" (neoment-room-test-ts 9 1 0)
                    :attachment '(:type audio :filename "f" :duration 12000 :size 12288)
                    :replying-to (copy-neoment-message
                                  (neoment-room-test-msg room "$c" "@bob:s" "hi"
                                                         (neoment-room-test-ts 8 0 0))))))
        (neoment-room-test-with-caps '(14 . 4)
          (neoment-room--message-lines room reply nil)
          (should (equal neoment-room-test-measured (list text))))))))

(ert-deftest neoment-room-attachment-bubble-cap-images ()
  (neoment-room-test
    (let ((attachments '(((:type audio :filename "f" :duration 12000 :size 12288) . "f")
                         ((:type image :mimetype "image/png") . "cat.png")
                         ((:type file :filename "a.pdf" :size 1536) . "a.pdf")
                         ((:type video :filename "v.mp4" :duration 5000) . "v.mp4")
                         ((:type location) . "here"))))
      (dolist (pair attachments)
        (let ((plain (car (neoment-room--attachment-bubble (car pair) (cdr pair)))))
          (neoment-room-test-with-caps '(14 . 4)
            (let ((bubble (car (neoment-room--attachment-bubble (car pair) (cdr pair)))))
              (should (neoment-room-test-capped-p bubble))
              (should (equal (substring-no-properties bubble)
                             (substring-no-properties plain)))
              (should (get-text-property 0 'neoment-attachment bubble))
              (should (get-text-property 0 'neoment-decoration bubble))))
          ;; Terminal: glyph caps only.
          (should-not (text-property-not-all 0 (length plain) 'display nil plain))
          (neoment-room-test-with-caps nil
            (let ((bubble (car (neoment-room--attachment-bubble (car pair) (cdr pair)))))
              (should-not (text-property-not-all 0 (length bubble) 'display nil bubble)))))))
    ;; The audio bubble text is unchanged.
    (neoment-room-test-with-caps '(14 . 4)
      (should (equal (substring-no-properties
                      (car (neoment-room--attachment-bubble
                            '(:type audio :filename "f" :duration 12000 :size 12288) "f")))
                     (neoment-room-test-bubble
                      (concat (neoment-icon 'audio) "  Audio: f │ 00:12 │ 12.00 KB")))))))

(ert-deftest neoment-room-quoted-attachment-bubble-cap-images ()
  (neoment-room-test
    (let* ((orig (neoment-room-test-msg
                  room "$a" "@alice:s" "f" (neoment-room-test-ts 9 0 0)
                  :attachment '(:type audio :filename "f" :duration 12000 :size 12288)))
           (reply (neoment-room-test-msg room "$b" "@bob:s" "nice" (neoment-room-test-ts 9 1 0)
                                         :replying-to (copy-neoment-message orig)))
           (quoted (lambda ()
                     (seq-find (lambda (line)
                                 (and (string-prefix-p (neoment-icon 'vertical_bar_thick)
                                                       line)
                                      (string-search "Audio" line)))
                               (mapcar #'car (neoment-room--message-lines room reply nil))))))
      (neoment-room-test-with-caps '(14 . 4)
        (let* ((line (funcall quoted))
               ;; Only the bubble is measured; the quote's caption is not.
               (measured (seq-filter (lambda (s) (string-search "Audio" s))
                                     neoment-room-test-measured))
               (start (string-search (car neoment-faces-bubble-edges-nerd) line))
               (end (string-search (cdr neoment-faces-bubble-edges-nerd) line)))
          (should line)
          (should (= (length measured) 1))
          (should (neoment-room-test-cap-p line start))
          (should (neoment-room-test-cap-p line end))
          (should (equal (substring-no-properties line start (1+ end))
                         (neoment-room-test-bubble
                          (concat (neoment-icon 'audio)
                                  "  Audio: f │ 00:12 │ 12.00 KB"))))))
      (let ((line (funcall quoted)))
        (should-not (text-property-not-all 0 (length line) 'display nil line))))))

(ert-deftest neoment-room-thread-bubble-cap-images ()
  (neoment-room-test
    (let ((plain (neoment-room--thread-bubble 3)))
      (should (equal (substring-no-properties plain)
                     (neoment-room-test-bubble (concat (neoment-icon 'reply) " 3 replies"))))
      (should-not (text-property-not-all 0 (length plain) 'display nil plain))
      (neoment-room-test-with-caps '(14 . 4)
        (let ((bubble (neoment-room--thread-bubble 3)))
          (should (neoment-room-test-capped-p bubble))
          (should (equal (substring-no-properties bubble) (substring-no-properties plain)))
          (should (get-text-property 0 'neoment-thread-indicator bubble))
          (should (get-text-property 0 'neoment-decoration bubble)))))))

(ert-deftest neoment-room-render-name-rules ()
  (neoment-room-test
    (neoment-test-set-member-name "!r:s" "@long:s" "ABCDEFGHIJKLMNOPQRSTUVWXY")
    (neoment-room-test-msg room "$1" "@long:s" "x" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$2" "@alice:s" "hi" (neoment-room-test-ts 9 12 44))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (equal (nth 1 lines) "09:00:00 ABCDEFGHIJKLMNOPQRS x"))
      (should (equal (nth 2 lines) "09:12:44               Alice hi")))
    ;; Colours are assigned in order of first appearance and stay stable.
    (should (eq (neoment-room--sender-face room "@long:s") 'neoment-user-1))
    (should (eq (neoment-room--sender-face room "@alice:s") 'neoment-user-2))))

(ert-deftest neoment-room-header-margin ()
  (neoment-room-test
    (neoment-test-set-member-name "!r:s" "@long:s" "ABCDEFGHIJKLMNOPQRSTUVWXY")
    (neoment-test-set-member-name "!r:s" "@heart:s" (apply #'concat (make-list 20 "❤️")))
    (neoment-test-set-member-name "!r:s" "@wide:s" (make-string 20 ?Ａ))
    (let ((msg (lambda (sender &rest props)
                 (apply #'neoment-message--create :id "$h" :sender sender :content "x"
                        :timestamp (neoment-room-test-ts 9 12 44) props))))
      (cl-flet ((margin (message)
                  (neoment-test-margin (neoment-room--header room message))))
        ;; Short and long names
        (should (equal (substring-no-properties (margin (funcall msg "@alice:s")))
                       "09:12:44               Alice "))
        (should (equal (substring-no-properties (margin (funcall msg "@long:s")))
                       "09:12:44 ABCDEFGHIJKLMNOPQRS "))
        ;; The anchor is one decoration character.
        (let ((header (neoment-room--header room (funcall msg "@alice:s"))))
          (should (= (length header) 1))
          (should (get-text-property 0 'neoment-decoration header)))
        ;; Wide and composed glyphs keep the margin text 29 columns wide.
        (save-window-excursion
          (with-temp-buffer
            (set-window-buffer nil (current-buffer))
            (dolist (sender '("@alice:s" "@long:s" "@heart:s" "@wide:s"))
              (should (= (string-width (margin (funcall msg sender)))
                         neoment-room-margin-width)))
            (should (equal (substring-no-properties (margin (funcall msg "@wide:s")))
                           (concat "09:12:44  " (make-string 9 ?Ａ) " ")))))
        ;; Redacted: the margin text is in the comment face.
        ;; The comment face comes first, so it wins over the name colour.
        (let ((m (margin (funcall msg "@bob:s" :was-redacted t))))
          (should (eq (car (ensure-list (get-text-property 0 'face m))) 'neoment-comment))
          (should (eq (car (ensure-list (get-text-property (string-search "Bob" m) 'face m)))
                      'neoment-comment)))
        ;; State: no anchor and no margin.
        (should (equal (neoment-room--header room (funcall msg "@carol:s" :is-state t)) ""))))
    ;; In the rendered text, the state line starts with its content.
    (neoment-room-test-msg room "$s" "@carol:s" "Membership: Carol joined the room"
                           (neoment-room-test-ts 9 1 0) :is-state t)
    (let ((line (nth 1 (split-string (neoment-room-render "!r:s") "\n"))))
      (should-not (neoment-test-margin line))
      (should (equal (substring-no-properties line) "Membership: Carol joined the room")))))

(ert-deftest neoment-room-text-scale-rerenders-reactions ()
  ;; Cap images are measured at render time, so a scale change in a
  ;; graphic window schedules one re-render of a buffer with reactions.
  (neoment-room-test
    (let ((buffer (generate-new-buffer "x"))
          (scheduled nil))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer buffer "!r:s")
            (should (memq #'neoment-room--text-scaled
                          (buffer-local-value 'text-scale-mode-hook buffer)))
            (save-window-excursion
              (set-window-buffer nil buffer)
              (with-current-buffer buffer
                (cl-letf (((symbol-function 'neoment-ui-schedule)
                           (lambda (b f) (push (cons b f) scheduled)))
                          ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                          ((symbol-function 'window-font-width) (lambda (&rest _) 10))
                          ((symbol-function 'frame-char-width) (lambda (&rest _) 10)))
                  (let ((inhibit-read-only t))
                    (erase-buffer)
                    (insert "text"))
                  ;; No reaction bubbles: nothing to re-measure.
                  (neoment-room--text-scaled)
                  (should-not scheduled)
                  (let ((inhibit-read-only t))
                    (insert (propertize "r" 'neoment-reaction '(:key "x"))))
                  (neoment-room--text-scaled)
                  (should (equal scheduled
                                 (list (cons buffer neoment-room--render-function))))
                  ;; Attachment and thread bubbles have cap images too.
                  (dolist (prop '(neoment-attachment neoment-thread-indicator))
                    (setq scheduled nil)
                    (let ((inhibit-read-only t))
                      (erase-buffer)
                      (insert "text" (propertize "b" prop t)))
                    (neoment-room--text-scaled)
                    (should (equal scheduled
                                   (list (cons buffer neoment-room--render-function))))
                    (setq scheduled nil)
                    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
                      (neoment-room--text-scaled))
                    (should-not scheduled))
                  ;; Terminal frames have no cap images.
                  (setq scheduled nil)
                  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
                    (neoment-room--text-scaled))
                  (should-not scheduled)))))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-mode-left-margin ()
  (neoment-room-test
    (let ((buffer (generate-new-buffer "x")))
      (neoment-room--setup-buffer buffer "!r:s")
      (should (= (buffer-local-value 'left-margin-width buffer) 29))
      (save-window-excursion
        (set-window-buffer nil buffer)
        (should (= (car (window-margins)) 29))
        ;; Every window that shows the buffer gets the margin.
        (let ((other (split-window)))
          (should (eq (window-buffer other) buffer))
          (should (= (car (window-margins other)) 29)))
        ;; Text scaling fits the margin to the scaled font in every
        ;; window.  Batch frames have 1-column glyphs, so fake a font
        ;; 1.2 times as wide as the frame's columns.
        (with-current-buffer buffer
          (cl-letf (((symbol-function 'window-font-width) (lambda (&rest _) 12))
                    ((symbol-function 'frame-char-width) (lambda (&rest _) 10)))
            (text-scale-set 1)
            (dolist (w (get-buffer-window-list buffer nil t))
              (should (= (car (window-margins w)) 35)))
            (should (= left-margin-width 35)))
          (text-scale-set 0)
          (should (= (car (window-margins)) 29))
          ;; Unchanged glyph sizes (terminal frames) keep 29 columns.
          (unless (display-graphic-p)
            (text-scale-set 1)
            (should (= left-margin-width 29))
            (should (= (car (window-margins)) 29))
            (text-scale-set 0))))
      ;; Scaled while not shown: the window that later shows it is fitted.
      (with-current-buffer buffer
        (cl-letf (((symbol-function 'window-font-width) (lambda (&rest _) 12))
                  ((symbol-function 'frame-char-width) (lambda (&rest _) 10)))
          (text-scale-set 1)
          (should (= left-margin-width 29))
          (save-window-excursion
            (set-window-buffer nil buffer)
            (should (memq #'neoment-room--window-shown window-buffer-change-functions))
            (neoment-room--window-shown (selected-window))
            (should (= (car (window-margins)) 35))
            (should (= left-margin-width 35))))
        (text-scale-set 0)
        (should (= left-margin-width 29)))
      (kill-buffer buffer))))

(ert-deftest neoment-room-mode-fringe-bar ()
  (neoment-room-test
    (let ((buffer (generate-new-buffer "x")))
      (neoment-room--setup-buffer buffer "!r:s")
      (should (= (buffer-local-value 'left-fringe-width buffer) 1))
      ;; The right fringe would also take the bar colour, so it is hidden.
      (should (= (buffer-local-value 'right-fringe-width buffer) 0))
      ;; Without a right fringe, wrapped rows would end in a backslash.
      ;; The user's standard display table is kept.
      (let ((standard-display-table (make-display-table)))
        (set-display-table-slot standard-display-table 'vertical-border ?│)
        (let ((other (generate-new-buffer "y")))
          (neoment-room--setup-buffer other "!r:s")
          (let ((table (buffer-local-value 'buffer-display-table other)))
            (should (eq (display-table-slot table 'vertical-border) ?│))
            (should (eq (display-table-slot table 'wrap) ?\s))
            (should-not (eq table standard-display-table)))
          (kill-buffer other)))
      (should (eq (display-table-slot (buffer-local-value 'buffer-display-table buffer)
                                      'wrap)
                  ?\s))
      (should (assq 'fringe (buffer-local-value 'face-remapping-alist buffer)))
      ;; Same colour as the date separator line.
      (should (eq (face-attribute 'neoment-room-bar :inherit) 'neoment-comment))
      (should (eq (get-text-property 0 'face (neoment-room--date-separator
                                               (neoment-room-test-ts 9 0 0)))
                  'neoment-comment))
      ;; Batch frames have no fringes; check the width only in a GUI frame.
      (when (display-graphic-p)
        (save-window-excursion
          (set-window-buffer nil buffer)
          (should (= (car (window-fringes)) 1))
          (should (= (cadr (window-fringes)) 0))))
      (kill-buffer buffer))))

(ert-deftest neoment-room-mode-gap-after-bar ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 12 44))
    (neoment-room-test-msg room "$b" "@bob:s" "one\ntwo" (neoment-room-test-ts 9 13 0))
    ;; No line carries its own prefix, which would override the gap.
    (let ((text (neoment-room-render "!r:s")))
      (should-not (text-property-not-all 0 (length text) 'line-prefix nil text))
      (should-not (text-property-not-all 0 (length text) 'wrap-prefix nil text)))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (should (equal line-prefix " "))
        (should (equal wrap-prefix " "))
        (goto-char (point-min))
        (search-forward "hi")
        (should (equal (filter-buffer-substring (line-beginning-position)
                                                (line-end-position))
                       "hi")))
      (kill-buffer buffer))))

(defun neoment-room-test-check-pad-name (name)
  "Check `neoment-room--pad-name' on NAME and return the visible part.
The result must be 19 columns wide, and its visible part a prefix of
NAME that ends on a glyph boundary."
  (let* ((result (neoment-room--pad-name name))
         (visible (string-trim-left result " +"))
         (end (length visible))
         (comp (and (> end 0)
                    (find-composition-internal (1- end) end name nil))))
    (should (= (string-width result) 19))
    (should (string-prefix-p visible name))
    (should (or (null comp) (<= (cadr comp) end)))
    visible))

(ert-deftest neoment-room-pad-name-display-width ()
  ;; `string-width' composes emoji sequences only in a buffer shown in a
  ;; window, as a room buffer is; ERT's own buffer is not shown.
  (save-window-excursion
    (with-temp-buffer
      (set-window-buffer nil (current-buffer))
      (neoment-room-test-pad-name-cases))))

(defun neoment-room-test-pad-name-cases ()
  "Check `neoment-room--pad-name' on names with wide and composed glyphs.
Emoji sequences compose to one 2-column glyph where Emacs can compose
them; Emacs builds without a window system do not, and measure each
character on its own, so expectations follow `string-width'."
  ;; Emoji + VS16: two characters, one 2-column glyph when composed.
  (let* ((heart-width (string-width "❤️"))
         (visible (neoment-room-test-check-pad-name
                   (apply #'concat (make-list 20 "❤️")))))
    (should (memq heart-width '(1 2)))
    (should (equal visible (apply #'concat (make-list (/ 19 heart-width) "❤️")))))
  ;; Fullwidth characters: nine fit (18 columns) after one space.
  (should (equal (neoment-room--pad-name (make-string 20 ?Ａ))
                 (concat " " (make-string 9 ?Ａ))))
  (neoment-room-test-check-pad-name (make-string 20 ?Ａ))
  ;; ZWJ family emoji: each shows whole or not at all.
  (let ((visible (neoment-room-test-check-pad-name
                  (apply #'concat (make-list 12 "👨‍👩‍👧‍👦")))))
    (should (string-suffix-p "👨‍👩‍👧‍👦" visible)))
  ;; Emoji sequences followed by text (`string-glyph-split' hangs here).
  (should (equal (string-trim-right
                  (neoment-room-test-check-pad-name "❤️ Alice Wonderland Smith"))
                 "❤️ Alice Wonderland"))
  (dolist (name '("Alice 👍🏽 Wonderland Smith" "👨‍👩‍👧 Alice Wonderland Smith"
                  "🇧🇷 Alice Wonderland Smith"))
    (neoment-room-test-check-pad-name name))
  ;; Huge names of zero-width characters are clipped before measuring.
  (let ((result (neoment-room--pad-name
                 (concat (make-string 100000 #x200b) "ABC"))))
    (should (= (string-width result) 19))
    (should (= (length result) (+ 19 200))))
  ;; Plain ASCII keeps its first 19 characters.
  (should (equal (neoment-room-test-check-pad-name "ABCDEFGHIJKLMNOPQRSTUVWXY")
                 "ABCDEFGHIJKLMNOPQRS")))

(ert-deftest neoment-room-render-date-change-and-blank-lines ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a\n   \nb" (neoment-room-test-ts 23 0 0 22))
    (neoment-room-test-msg room "$2" "@alice:s" "c" (neoment-room-test-ts 1 0 0 23))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (string-search " Sunday November 22, 2026 " (nth 0 lines)))
      (should (equal (nth 2 lines) ""))
      (should (string-search " Monday November 23, 2026 " (nth 4 lines)))
      (should (string-prefix-p "01:00:00" (nth 5 lines)))
      ;; Separators are bare 60-column rules.
      (dolist (sep (list (nth 0 lines) (nth 4 lines)))
        (should (string-prefix-p "─" sep))
        (should (= (string-width sep) 60))))))

(ert-deftest neoment-room-render-attachments ()
  (should (equal (neoment-room-format-bytes 1536) "1.50 KB"))
  (should (equal (neoment-room-format-bytes nil) "?.? B"))
  (should (equal (neoment-room-format-bytes 10) "10.00 B"))
  (should (equal (neoment-room-format-duration 61000) "01:01"))
  (should (equal (neoment-room-format-duration 3723000) "01:02:03"))
  (should (equal (neoment-room-format-duration nil) "--:--"))
  (neoment-room-test
    (cl-flet ((bubble (att body)
                (let* ((b (neoment-room--attachment-bubble att body)))
                  (cons (substring-no-properties (car b)) (cdr b)))))
      (should (equal (bubble '(:type file :filename "a.pdf" :size 1536) "a.pdf")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'file) "  File: a.pdf │ 1.50 KB"))
                           nil)))
      (should (equal (bubble '(:type audio :filename "s.ogg") "s.ogg")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'audio)
                                                             "  Audio: s.ogg │ --:-- │ ?.? B"))
                           nil)))
      (should (equal (bubble '(:type image :mimetype "image/png") "cat.png")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'image) "  Image: cat.png")) nil)))
      ;; An empty filename counts as none, as in the edit prefill.
      (should (equal (bubble '(:type image :filename "" :mimetype "image/png") "cat.png")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'image) "  Image: cat.png")) nil)))
      (should (equal (bubble '(:type image :filename "" :mimetype "image/png") "look at this")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'image) "  Image"))
                           "look at this")))
      (should (equal (bubble '(:type image :mimetype "image/png") "look at this")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'image) "  Image"))
                           "look at this")))
      (should (equal (bubble '(:type video :filename "v.mp4" :duration 5000 :size 2048) "v.mp4")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'video)
                                                             "  Video: v.mp4 │ 00:05 │ 2.00 KB"))
                           nil)))
      (should (equal (bubble '(:type location :url "https://maps") "Here")
                     (cons (neoment-room-test-bubble (concat (neoment-icon 'location) "  Location"))
                           "Here"))))))

(ert-deftest neoment-room-render-marker-rules ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$2" "@carol:s" "Membership: Carol joined the room"
                           (neoment-room-test-ts 9 1 0) :is-state t)
    (setf (neoment-room-fully-read room) "$1")
    (should-not (string-search "New messages" (neoment-room-test-plain "!r:s")))
    (neoment-room-test-msg room "$3" "@bob:s" "b" (neoment-room-test-ts 9 2 0))
    (let ((marker (seq-find (lambda (l) (string-search "New messages" l))
                            (neoment-room-test-displayed "!r:s"))))
      (should marker)
      (should (string-prefix-p "─" marker))
      (should (= (string-width marker) 60)))))

;;;; Unread marker fallback

(defun neoment-room-test-raw (room id ts &optional type)
  "Store a raw event ID of TYPE (default a reaction) at TS in ROOM."
  (puthash id `((event_id . ,id) (type . ,(or type "m.reaction"))
                (origin_server_ts . ,ts))
           (neoment-room-events room)))

(defun neoment-room-test-marker-between (room-id before after &optional thread)
  "Return non-nil when ROOM-ID (THREAD) shows the marker between BEFORE and AFTER.
BEFORE and AFTER are substrings of the lines around the marker."
  (let* ((lines (neoment-room-test-displayed room-id thread))
         (i (seq-position lines nil
                          (lambda (l _) (string-search "New messages" l)))))
    (and i (> i 0)
         (string-search before (nth (1- i) lines))
         (string-search after (nth (1+ i) lines)))))

(defmacro neoment-room-test-anchor (&rest body)
  "Run BODY with messages A (09:00) and C (09:10) of a fresh test room.
BODY sees `room', `a', `c' and `messages' (the list of A and C)."
  (declare (indent 0) (debug t))
  `(neoment-room-test
     (let* ((a (neoment-room-test-msg room "$a" "@alice:s" "a" (neoment-room-test-ts 9 0 0)))
            (c (neoment-room-test-msg room "$c" "@bob:s" "c" (neoment-room-test-ts 9 10 0)))
            (messages (list a c)))
       (ignore a c messages)
       ,@body)))

(ert-deftest neoment-room-unread-anchor-exact-and-nil ()
  (neoment-room-test-anchor
    (should (eq (neoment-room--unread-anchor room messages "$c") c))
    (should-not (neoment-room--unread-anchor room messages nil))))

(ert-deftest neoment-room-unread-anchor-reaction-and-tie ()
  (neoment-room-test-anchor
    ;; A reaction between the two messages.
    (neoment-room-test-raw room "$r" (neoment-room-test-ts 9 5 0))
    (should (eq (neoment-room--unread-anchor room messages "$r") a))
    ;; A tie goes to the message.
    (neoment-room-test-raw room "$tie" (neoment-room-test-ts 9 10 0))
    (should (eq (neoment-room--unread-anchor room messages "$tie") c))))

(ert-deftest neoment-room-unread-anchor-unknown-and-older ()
  (neoment-room-test-anchor
    (should-not (neoment-room--unread-anchor room messages "$unknown"))
    ;; A raw event older than every message.
    (neoment-room-test-raw room "$old" (neoment-room-test-ts 8 0 0))
    (should-not (neoment-room--unread-anchor room messages "$old"))))

(defmacro neoment-room-test-edited-anchor (&rest body)
  "Run BODY with message A (09:00) edited by event $e and C (09:10).
BODY sees `room', `a', `c' and `messages' (the list of A and C)."
  (declare (indent 0) (debug t))
  `(neoment-room-test
     (let* ((a (neoment-room-test-msg room "$a" "@alice:s" "a" (neoment-room-test-ts 9 0 0)
                                      :edit-data (list :id "$a"
                                                       :timestamp (neoment-room-test-ts 9 7 0))))
            (c (neoment-room-test-msg room "$c" "@bob:s" "c" (neoment-room-test-ts 9 10 0)))
            (messages (list a c)))
       (ignore a c messages)
       ;; The stored message carries the latest edit's id.
       (setf (neoment-message-id a) "$e")
       ,@body)))

(ert-deftest neoment-room-unread-anchor-edit-without-raw-event ()
  ;; With no raw event for $e, `neoment-room-event-timestamp' falls back to
  ;; `neoment-room-find-message', which matches `neoment-message-id', and
  ;; yields the timestamp of the edit kept in A's edit data.
  (neoment-room-test-edited-anchor
    (should (eq (neoment-room--unread-anchor room messages "$e") a))))

(ert-deftest neoment-room-unread-anchor-edit-with-raw-event ()
  (neoment-room-test-edited-anchor
    (neoment-room-test-raw room "$e" (neoment-room-test-ts 9 7 0) "m.room.message")
    (should (eq (neoment-room--unread-anchor room messages "$e") a))))

(ert-deftest neoment-room-render-marker-fallback-reaction ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (neoment-room-test-raw room "$r" (neoment-room-test-ts 9 5 0))
    (setf (neoment-room-fully-read room) "$r")
    (should (neoment-room-test-marker-between "!r:s" "first" "second"))))

(ert-deftest neoment-room-render-marker-fallback-edit ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0)
                           :edit-data '(:id "$a" :timestamp 1))
    ;; The stored message carries the latest edit's id.
    (setf (neoment-message-id (gethash "$a" (neoment-room-messages room))) "$e")
    (neoment-room-test-raw room "$e" (neoment-room-test-ts 9 7 0) "m.room.message")
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (setf (neoment-room-fully-read room) "$e")
    (should (neoment-room-test-marker-between "!r:s" "first" "second"))))

(ert-deftest neoment-room-render-marker-fallback-thread-reply ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0)
                           :thread-replies-count 2)
    (neoment-room-test-msg room "$t" "@bob:s" "reply one" (neoment-room-test-ts 9 5 0)
                           :thread-root-id "$a")
    (neoment-room-test-msg room "$u" "@carol:s" "reply two" (neoment-room-test-ts 9 6 0)
                           :thread-root-id "$a")
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (setf (neoment-room-fully-read room) "$t")
    ;; Main buffer: T is hidden, so the marker falls back to A.
    (should (neoment-room-test-marker-between "!r:s" "replies" "second"))
    ;; Thread buffer: T is shown, so the marker follows it exactly.
    (should (neoment-room-test-marker-between "!r:s" "reply one" "reply two" "$a"))))

(ert-deftest neoment-room-render-marker-fallback-thread-main-event ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0)
                           :thread-replies-count 2)
    (neoment-room-test-msg room "$t" "@bob:s" "reply one" (neoment-room-test-ts 9 5 0)
                           :thread-root-id "$a")
    (neoment-room-test-msg room "$u" "@carol:s" "reply two" (neoment-room-test-ts 9 6 0)
                           :thread-root-id "$a")
    ;; A main-timeline message between the two replies.
    (neoment-room-test-msg room "$m" "@dave:s" "middle" (neoment-room-test-ts 9 5 30))
    (setf (neoment-room-fully-read room) "$m")
    ;; Thread buffer: M is not shown, so the marker follows the newest reply
    ;; at or before it.
    (should (neoment-room-test-marker-between "!r:s" "reply one" "reply two" "$a"))))

(ert-deftest neoment-room-render-marker-fallback-pending ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (neoment-test-pending-reaction room "$r" (neoment-room-test-ts 9 5 0))
    (setf (neoment-room-fully-read room) "$r")
    (should (neoment-room-test-marker-between "!r:s" "first" "second"))))

(ert-deftest neoment-room-unread-anchor-kept-timestamp ()
  (neoment-room-test-anchor
    (neoment-room-set-fully-read room "$r" (neoment-room-test-ts 9 5 0))
    (should (eq (neoment-room--unread-anchor room messages "$r") a))
    ;; Another id does not use the kept timestamp.
    (should-not (neoment-room--unread-anchor room messages "$other"))))

(ert-deftest neoment-room-render-marker-fallback-kept-timestamp ()
  (neoment-room-test
    ;; The marker moves to R, then R arrives, then the buffer closes.
    (neoment-events-handle
     room '((type . "m.fully_read") (content . ((event_id . "$r")))))
    (neoment-test-pending-reaction room "$r" (neoment-room-test-ts 9 5 0))
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (should-not (neoment-room-event-timestamp room "$r"))
    ;; Reopened with only A and C loaded.
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (setf (neoment-room-unread-activity room)
          `(:timestamp ,(neoment-room-test-ts 9 0 0) :event-id "$a" :age 0))
    (should-not (neoment-room-unread-p room))
    (should (neoment-room-test-marker-between "!r:s" "first" "second"))))

(ert-deftest neoment-room-render-marker-fallback-unknown ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (setf (neoment-room-fully-read room) "$unknown")
    (should-not (string-search "New messages" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-render-marker-fallback-older ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$c" "@bob:s" "second" (neoment-room-test-ts 9 10 0))
    (neoment-room-test-raw room "$old" (neoment-room-test-ts 8 0 0))
    (setf (neoment-room-fully-read room) "$old")
    (should-not (string-search "New messages" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-render-marker-fallback-only-state-after ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$j" "@carol:s" "Membership: Carol joined the room"
                           (neoment-room-test-ts 9 10 0) :is-state t)
    (neoment-room-test-raw room "$r" (neoment-room-test-ts 9 5 0))
    (setf (neoment-room-fully-read room) "$r")
    (should-not (string-search "New messages" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-render-tombstone-and-reply-placeholder ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0)
                           :replying-to (neoment-message--create :id "$x" :placeholder t))
    (setf (neoment-room-tombstone room) '(:body "This room has been upgraded"
                                                :replacement-room "!new:s"))
    (let* ((text (neoment-room-render "!r:s"))
           (lines (neoment-room-test-displayed "!r:s")))
      (should (equal (nth 1 lines) "09:00:00               Alice ┃ …"))
      (should (equal (last lines 4)
                     (list ""
                           "This room has been upgraded"
                           "New room: !new:s"
                           "Press RET here or ] to go to the new room.")))
      (should (eq (get-text-property (string-search "New room" text) 'face text)
                  'neoment-tombstone))
      (dolist (sub '("This room has been upgraded" "New room" "Press RET"))
        (should (eq (get-text-property (string-search sub text) 'keymap text)
                    neoment-room-upgrade-map))
        (should (eq (get-text-property (string-search sub text) 'neoment-upgrade text)
                    'replacement))))))

;;;; Room upgrades (issue #301)

(defun neoment-room-test-upgrade-route (routes)
  "Return an HTTP handler answering by URL from ROUTES.
ROUTES is a list of (SUBSTRING . RESULT)."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (or (cdr (seq-find (lambda (route) (string-search (car route) url)) routes))
          (error "Unexpected request %s" url)))))

(defun neoment-room-test-requests-to (substring)
  "Return the captured requests whose URL contains SUBSTRING."
  (seq-filter (lambda (r) (string-search substring (plist-get r :url)))
              neoment-test--requests))

(defun neoment-room-test-joined-room (room-id)
  "Return the room ROOM-ID with the user as a member."
  (let ((other (neoment-get-room room-id)))
    (puthash "@me:s" t (neoment-room-members other))
    other))

(defmacro neoment-room-test-in-room (&rest body)
  "Run BODY in a temporary room buffer of !r:s, recording opened rooms.
In BODY, `opened' lists the rooms opened, newest first."
  (declare (indent 0))
  `(let ((opened nil))
     (cl-letf (((symbol-function 'neoment-rooms-open-room)
                (lambda (id &optional _) (push id opened))))
       (with-temp-buffer
         (setq neoment--room-id "!r:s")
         ,@body))))

(ert-deftest neoment-room-join-or-open-passes-via ()
  (neoment-room-test
    (neoment-test-with-http (lambda (_) '(:ok ((room_id . "!new:t"))))
      (neoment-room-test-in-room
        (neoment-room--join-or-open "!new:t" '("t" "x"))
        (let ((req (car neoment-test--requests)))
          (should (string-suffix-p "/join/%21new%3At" (plist-get req :url)))
          (should (equal (plist-get req :query) '((via "s" "matrix.org" "t" "x")))))
        (should (neoment-test-message-p "Successfully joined room !new:t"))
        (should (equal opened '("!new:t")))))))

(ert-deftest neoment-room-upgrade-via-servers ()
  (neoment-room-test
    (let ((old (neoment-get-room "!old:s")))
      (dolist (member '("@a:x" "@b:x" "@c:y" "@d:z"))
        (puthash member t (neoment-room-members old)))
      ;; Target, sender, then member servers, most common first.
      (should (equal (neoment-room--upgrade-via old "!new:t" "@admin:s")
                     '("t" "s" "x" "y" "z")))
      ;; No repeats.
      (should (equal (neoment-room--upgrade-via old "!new:x" "@admin:y")
                     '("x" "y" "z")))
      ;; A room id without a server part (room version 12).
      (should (equal (neoment-room--upgrade-via old "!abcdef" "@admin:s")
                     '("s" "x" "y" "z")))
      ;; At most three member servers.
      (puthash "@e:w" t (neoment-room-members old))
      (puthash "@f:w" t (neoment-room-members old))
      (puthash "@g:w" t (neoment-room-members old))
      (should (equal (neoment-room--upgrade-via old "!new:t" "@admin:s")
                     '("t" "s" "w" "x" "y")))
      ;; A missing sender is left out.
      (should (equal (neoment-room--upgrade-via old "!abcdef" nil)
                     '("w" "x" "y")))
      ;; The user's own server takes none of the three places.
      (dolist (member '("@h:s" "@i:s" "@j:s" "@k:s"))
        (puthash member t (neoment-room-members old)))
      (should (equal (neoment-room--upgrade-via old "!abcdef" nil)
                     '("w" "x" "y"))))))

(ert-deftest neoment-room-goto-replacement-without-target ()
  (neoment-room-test
    (neoment-room-test-in-room
      (neoment-room-goto-replacement)
      (should (neoment-test-message-p "This room has not been upgraded"))
      (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room nil))
      (neoment-room-goto-replacement)
      (should (neoment-test-message-p "This room's upgrade names no new room"))
      (should-not neoment-test--requests)
      (should-not opened))))

(ert-deftest neoment-room-goto-replacement-opens-joined-room ()
  (neoment-room-test
    (neoment-room-test-joined-room "!new:s")
    (setf (neoment-room-tombstone room)
          '(:body "Moved" :replacement-room "!new:s" :sender "@admin:s"))
    (neoment-room-test-in-room
      (neoment-room-goto-replacement)
      (should (equal opened '("!new:s")))
      (should-not neoment-test--requests))))

(ert-deftest neoment-room-goto-replacement-joins ()
  (neoment-room-test
    (setf (neoment-room-tombstone room)
          '(:body "Moved" :replacement-room "!new:t" :sender "@admin:u"))
    (puthash "@alice:s" t (neoment-room-members room))
    (puthash "@bob:x" t (neoment-room-members room))
    (neoment-test-with-http (lambda (_) '(:ok ((room_id . "!new:t"))))
      (neoment-room-test-in-room
        (neoment-room-goto-replacement)
        (should (neoment-test-message-p "Joining !new:t..."))
        (let ((req (car neoment-test--requests)))
          (should (eq (plist-get req :method) 'post))
          (should (string-suffix-p "/join/%21new%3At" (plist-get req :url)))
          ;; Then the servers of the members of !r:s.
          (should (equal (plist-get req :query)
                         '((via "s" "matrix.org" "t" "u" "x")))))
        (should (equal opened '("!new:t")))))))

(ert-deftest neoment-room-goto-replacement-join-refused ()
  (neoment-room-test
    (setf (neoment-room-tombstone room)
          '(:body "Moved" :replacement-room "!new:t" :sender "@admin:u"))
    (neoment-test-with-http
        (neoment-room-test-upgrade-route
         '(("/join/" . (:error (:status 403 :errcode "M_FORBIDDEN"
                                :error "You are not invited")))
           ("/room_summary/" . (:ok ((room_id . "!new:t") (join_rule . "invite"))))))
      (neoment-room-test-in-room
        (neoment-room-goto-replacement)
        (let ((summary (car (neoment-room-test-requests-to "/room_summary/"))))
          (should (equal (plist-get summary :query) '((via "s" "matrix.org" "t" "u")))))
        (should (neoment-test-message-p "Failed to join room !new:t: You are not invited"))
        (should-not opened)))))

(ert-deftest neoment-room-goto-replacement-join-failed ()
  (neoment-room-test
    (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:t"))
    (neoment-test-with-http (lambda (_) '(:error (:status 404 :error "No such room")))
      (neoment-room-test-in-room
        (neoment-room-goto-replacement)
        (should (neoment-test-message-p "Failed to join room !new:t: No such room"))
        (should-not opened)))))

(ert-deftest neoment-room-goto-predecessor-without-target ()
  (neoment-room-test
    (neoment-room-test-in-room
      (neoment-room-goto-predecessor)
      (should (neoment-test-message-p "This room does not continue an older room"))
      (should-not neoment-test--requests)
      (should-not opened))))

(ert-deftest neoment-room-goto-predecessor-opens-joined-room ()
  (neoment-room-test
    (neoment-room-test-joined-room "!old:s")
    (setf (neoment-room-predecessor room) '(:room-id "!old:s" :sender "@admin:s"))
    (neoment-room-test-in-room
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (&rest _) (error "No question expected"))))
        (neoment-room-goto-predecessor))
      (should (equal opened '("!old:s")))
      (should-not neoment-test--requests))))

(defmacro neoment-room-test-predecessor-choice (choice &rest body)
  "Run BODY after `neoment-room-goto-predecessor' answered with CHOICE.
The user is not in the predecessor !old:t of !r:s.  In BODY, `asked'
holds the question, `previewed' the arguments of the preview, and
`opened' the rooms opened."
  (declare (indent 1))
  `(neoment-room-test
     (require 'neoment-preview)
     (puthash "@alice:s" t (neoment-room-members room))
     (setf (neoment-room-predecessor room)
           '(:room-id "!old:t" :event-id "$tomb" :sender "@admin:u"))
     (let ((asked nil) (previewed nil))
       (neoment-test-with-http (lambda (_) '(:ok ((room_id . "!old:t"))))
         (neoment-room-test-in-room
           (cl-letf (((symbol-function 'read-multiple-choice)
                      (lambda (prompt choices &rest _)
                        (push (cons prompt choices) asked)
                        (assq ,choice choices)))
                     ((symbol-function 'neoment-preview-room)
                      (lambda (&rest args) (setq previewed args))))
             (neoment-room-goto-predecessor))
           ,@body)))))

(ert-deftest neoment-room-goto-predecessor-join ()
  (neoment-room-test-predecessor-choice ?j
    (should (equal asked '(("You are not in the old room"
                            (?j "Join") (?p "Preview") (?c "Cancel")))))
    (should (neoment-test-message-p "Joining !old:t..."))
    (let ((req (car neoment-test--requests)))
      (should (string-suffix-p "/join/%21old%3At" (plist-get req :url)))
      (should (equal (plist-get req :query) '((via "s" "matrix.org" "t" "u")))))
    (should (equal opened '("!old:t")))
    (should-not previewed)))

(ert-deftest neoment-room-goto-predecessor-preview ()
  (neoment-room-test-predecessor-choice ?p
    (should (equal previewed '("!old:t" ("t" "u"))))
    (should-not neoment-test--requests)
    (should-not opened)))

(ert-deftest neoment-room-goto-predecessor-cancel ()
  (neoment-room-test-predecessor-choice ?c
    (should asked)
    (should-not previewed)
    (should-not neoment-test--requests)
    (should-not opened)))

(defun neoment-room-test-key-at (substring)
  "Return the command `RET' runs on SUBSTRING in the current buffer."
  (goto-char (point-min))
  (search-forward substring)
  (key-binding (kbd "RET")))

(ert-deftest neoment-room-tombstone-notice-ret ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-tombstone room)
          '(:body "Moved" :replacement-room "!new:s" :sender "@admin:s"))
    (let ((buffer (neoment-room-test-buffer))
          (called nil))
      (unwind-protect
          (with-current-buffer buffer
            (cl-letf (((symbol-function 'neoment-room-goto-replacement)
                       (lambda () (interactive) (push 'replacement called)))
                      ((symbol-function 'neoment-room-compose)
                       (lambda () (interactive) (push 'compose called))))
              (dolist (sub '("Moved" "New room: !new:s" "Press RET"))
                (call-interactively (neoment-room-test-key-at sub)))
              (should (equal called '(replacement replacement replacement)))
              ;; RET on a message still composes.
              (should (eq (neoment-room-test-key-at "hello") 'neoment-room-compose))
              (setq called nil)
              (call-interactively (neoment-room-test-key-at "hello"))
              (should (equal called '(compose)))))
        (kill-buffer buffer)))))

;; Review of PR #304: point-max after the notice gets the rear-sticky
;; keymap, so RET there must go to the new room too.
(ert-deftest neoment-room-tombstone-notice-ret-at-point-max ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-tombstone room)
          '(:body "Moved" :replacement-room "!new:s" :sender "@admin:s"))
    (let ((buffer (neoment-room-test-buffer))
          (called nil))
      (unwind-protect
          (with-current-buffer buffer
            (cl-letf (((symbol-function 'neoment-room-goto-replacement)
                       (lambda () (interactive) (push 'replacement called)))
                      ((symbol-function 'neoment-room-compose)
                       (lambda () (interactive) (push 'compose called))))
              (goto-char (point-max))
              (call-interactively (key-binding (kbd "RET")))
              (should (equal called '(replacement)))))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-tombstone-notice-read-only ()
  (neoment-room-test
    (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
    (let ((text (neoment-room-render-room room nil t)))
      (should (string-suffix-p "Moved\nNew room: !new:s" (substring-no-properties text)))
      (dotimes (i (length text))
        (should-not (get-text-property i 'keymap text))
        (should-not (get-text-property i 'neoment-upgrade text))))))

(ert-deftest neoment-room-tombstone-notice-without-replacement ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-tombstone room) '(:body "Moved"))
    (should (equal (last (neoment-room-test-displayed "!r:s") 2) '("" "Moved")))
    (let ((buffer (neoment-room-test-buffer)))
      (unwind-protect
          (with-current-buffer buffer
            (should (eq (neoment-room-test-key-at "Moved") 'neoment-room-compose)))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-tombstone-notice-rebound-key ()
  (neoment-room-test
    (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
    (let ((neoment-room-mode-map (copy-keymap neoment-room-mode-map)))
      (keymap-unset neoment-room-mode-map "]" t)
      (keymap-set neoment-room-mode-map "C-c n" #'neoment-room-goto-replacement)
      (should (equal (car (last (neoment-room-test-displayed "!r:s")))
                     "Press RET here or C-c n to go to the new room.")))))

(defconst neoment-room-test-predecessor-line
  "This room continues an older room. Press RET here or [ to open it."
  "The predecessor line with the default key.")

(ert-deftest neoment-room-predecessor-line ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (let ((first (car (neoment-room-test-displayed "!r:s"))))
      (setf (neoment-room-predecessor room) '(:room-id "!old:s" :sender "@admin:s"))
      (let ((lines (neoment-room-test-displayed "!r:s"))
            (text (neoment-room-render "!r:s")))
        (should (equal (nth 0 lines) neoment-room-test-predecessor-line))
        (should (equal (nth 1 lines) ""))
        ;; Line 3 is the date separator line 1 was before.
        (should (equal (nth 2 lines) first))
        (should (eq (get-text-property 0 'face text) 'neoment-comment))
        (should (get-text-property 0 'neoment-decoration text))
        (should (eq (get-text-property 0 'keymap text) neoment-room-upgrade-map))
        (should (eq (get-text-property 0 'neoment-upgrade text) 'predecessor))))))

(ert-deftest neoment-room-predecessor-line-empty-timeline ()
  (neoment-room-test
    (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
    (should (string-prefix-p neoment-room-test-predecessor-line
                             (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-predecessor-line-empty-tombstoned-timeline ()
  ;; One empty line between the predecessor line and the tombstone.
  (neoment-room-test
    (setf (neoment-room-predecessor room) '(:room-id "!old:s")
          (neoment-room-tombstone room) '(:body "Moved"))
    (should (equal (neoment-room-test-plain "!r:s")
                   (concat neoment-room-test-predecessor-line "\n\nMoved")))
    ;; Without anything after it, no empty line follows.
    (setf (neoment-room-tombstone room) nil)
    (should (equal (neoment-room-test-plain "!r:s") neoment-room-test-predecessor-line))))

(ert-deftest neoment-room-predecessor-line-added-keeps-point ()
  ;; Review of PR #304: the predecessor lines appearing in a re-render
  ;; (after the m.room.create fetch) must not move point off the notice.
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-tombstone room)
          '(:body "Moved" :replacement-room "!new:s" :sender "@admin:s"))
    (let ((buffer (neoment-room-test-buffer)))
      (unwind-protect
          (with-current-buffer buffer
            (goto-char (point-max))
            (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
            (neoment-room-render-buffer)
            (should (string-prefix-p neoment-room-test-predecessor-line (buffer-string)))
            (should (= (point) (point-max)))
            ;; A non-message line in the middle keeps its line and column.
            (goto-char (point-min))
            (search-forward "New r")
            (setf (neoment-room-predecessor room) nil)
            (neoment-room-render-buffer)
            (should (looking-at "oom: !new:s"))
            (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
            (neoment-room-render-buffer)
            (should (looking-at "oom: !new:s")))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-predecessor-line-not-in-thread-or-preview ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$t" "@bob:s" "reply" (neoment-room-test-ts 9 1 0)
                           :thread-root-id "$a")
    (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
    (should-not (string-search "older room" (neoment-room-test-plain "!r:s" "$a")))
    (should-not (string-search "older room"
                               (substring-no-properties
                                (neoment-room-render-room room nil t))))))

(ert-deftest neoment-room-predecessor-line-copy-and-ret ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
    (let ((buffer (neoment-room-test-buffer))
          (called nil))
      (unwind-protect
          (with-current-buffer buffer
            (should-not (string-search "older room"
                                       (filter-buffer-substring (point-min) (point-max))))
            (cl-letf (((symbol-function 'neoment-room-goto-predecessor)
                       (lambda () (interactive) (push 'predecessor called))))
              (call-interactively (neoment-room-test-key-at "older room"))
              (should (equal called '(predecessor)))))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-upgrade-keys ()
  (should (eq (keymap-lookup neoment-room-mode-map "]") 'neoment-room-goto-replacement))
  (should (eq (keymap-lookup neoment-room-mode-map "[") 'neoment-room-goto-predecessor)))

(ert-deftest neoment-room-upgrade-menu-predicates ()
  (neoment-room-test
    (let ((transient--original-buffer nil))
      (with-temp-buffer
        (setq neoment--room-id "!r:s")
        (should-not (neoment-room--may-goto-replacement-p))
        (should-not (neoment-room--may-goto-predecessor-p))
        (setf (neoment-room-tombstone room) '(:body "Moved"))
        (should-not (neoment-room--may-goto-replacement-p))
        (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
        (should (neoment-room--may-goto-replacement-p))
        (should-not (neoment-room--may-goto-predecessor-p))
        (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
        (should (neoment-room--may-goto-predecessor-p))))))

;;;; Markdown styling

(defun neoment-room-test-faces (string sub &optional from)
  "Return the faces at the start of SUB in STRING, searching from FROM."
  (ensure-list (get-text-property (string-search sub string from) 'face string)))

(defun neoment-room-test-visible (string)
  "Return the text of STRING without the characters hidden as markup."
  (let ((result nil))
    (dotimes (i (length string))
      (unless (eq (get-text-property i 'invisible string) 'neoment-markup)
        (push (aref string i) result)))
    (concat (nreverse result))))

(defun neoment-room-test-no-face-p (string face)
  "Return non-nil when no character of STRING has FACE."
  (let ((found nil))
    (dotimes (i (length string))
      (when (memq face (ensure-list (get-text-property i 'face string)))
        (setq found t)))
    (not found)))

(ert-deftest neoment-room-style-emphasis ()
  (neoment-room-test
    ;; Bold text
    (let ((s (neoment-room--style-body "say **this** now")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "this")))
      (should (equal (neoment-room-test-visible s) "say this now"))
      (should (neoment-room-test-no-face-p (substring s 0 4) 'neoment-bold))
      (should (neoment-room-test-no-face-p (substring s 12) 'neoment-bold)))
    (let ((s (neoment-room--style-body "a __b__ c")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "b")))
      (should (equal (neoment-room-test-visible s) "a b c")))
    ;; Italic forwarded notice
    (let ((s (neoment-room--style-body
              (neoment-markdown-from-html "<p data-mx-forwarded-notice>Forwarded message</p>hello"))))
      (should (memq 'neoment-italic (neoment-room-test-faces s "↪️ Forwarded:")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "Forwarded:"))))
    (let ((s (neoment-room--style-body "an *it* word")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "it")))
      (should (equal (neoment-room-test-visible s) "an it word")))
    ;; Underscores inside a word
    (should (neoment-room-test-no-face-p (neoment-room--style-body "snake_case_name")
                                         'neoment-italic))
    ;; Lone asterisk
    (should (neoment-room-test-no-face-p (neoment-room--style-body "2 * 3 * 4") 'neoment-italic))
    ;; Strikethrough
    (let ((s (neoment-room--style-body "~~old~~ new")))
      (should (memq 'neoment-strike (neoment-room-test-faces s "old")))
      (should (neoment-room-test-no-face-p (substring s 7) 'neoment-strike)))
    ;; Nested italic in bold
    (let ((s (neoment-room--style-body "**a *b* c**")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "b")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "b"))))
    ;; Italic around bold, as converted from <em>a <strong>b</strong> c</em>
    (let ((s (neoment-room--style-body
              (neoment-markdown-from-html "<em>a <strong>b</strong> c</em>"))))
      (should (equal s "*a **b** c*"))
      (should (equal (neoment-room-test-visible s) "a b c"))
      (should (memq 'neoment-italic (neoment-room-test-faces s "a")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "b")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "b")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "c")))
      (should (neoment-room-test-no-face-p (substring s 3 4) 'neoment-bold)))
    (let ((s (neoment-room--style-body "_a **b** c_ and ~~x *y* z~~")))
      (should (equal (neoment-room-test-visible s) "a b c and x y z"))
      (should (memq 'neoment-italic (neoment-room-test-faces s "c")))
      (should (memq 'neoment-strike (neoment-room-test-faces s "y")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "y"))))
    ;; Bold around italic at the edges
    (let ((s (neoment-room--style-body "**a *b***")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "a")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "b"))))
    (let ((s (neoment-room--style-body "***x*** and **y***")))
      (should (equal (neoment-room-test-visible s) "x and y*"))
      (should (memq 'neoment-bold (neoment-room-test-faces s "x")))
      (should (memq 'neoment-italic (neoment-room-test-faces s "x")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "y")))
      (should-not (memq 'neoment-italic (neoment-room-test-faces s "y"))))
    ;; An emphasis doesn't continue onto the next line.
    (let ((s (neoment-room--style-body "*a\nb*")))
      (should (equal (neoment-room-test-visible s) "*a\nb*")))
    ;; Markers are hideable markup, in the markup face.
    (let ((s (neoment-room--style-body "**this**")))
      (should (eq (get-text-property 0 'invisible s) 'neoment-markup))
      (should (memq 'neoment-markup (neoment-room-test-faces s "**")))
      (should-not (text-property-any 0 (length s) 'neoment--protected t s)))))

(ert-deftest neoment-room-style-inline-code ()
  (neoment-room-test
    ;; Inline code keeps asterisks
    (let ((s (neoment-room--style-body "run `a**b**c`")))
      (should (memq 'neoment-code (neoment-room-test-faces s "a**b**c")))
      (should (neoment-room-test-no-face-p s 'neoment-bold))
      (should (equal (neoment-room-test-visible s) "run a**b**c")))
    ;; No link inside code
    (let ((s (neoment-room--style-body "`[a](https://x)`")))
      (should-not (get-text-property 2 'neoment-link s))
      (should (equal (neoment-room-test-visible s) "[a](https://x)")))))

(ert-deftest neoment-room-style-headings ()
  (neoment-room-test
    ;; Second-level heading
    (let ((s (neoment-room--style-body "## Notes")))
      (should (equal (neoment-room-test-visible s) "## Notes"))
      (dotimes (i (length s))
        (should (memq 'neoment-heading (ensure-list (get-text-property i 'face s))))))
    (let ((s (neoment-room--style-body "intro\n# Title\n#tag")))
      (should (memq 'neoment-heading (neoment-room-test-faces s "# Title")))
      (should (neoment-room-test-no-face-p (substring s 0 6) 'neoment-heading))
      (should-not (memq 'neoment-heading (neoment-room-test-faces s "#tag"))))))

(ert-deftest neoment-room-style-links ()
  (neoment-room-test
    ;; Mention shows the name
    (let ((s (neoment-room--style-body "hi [Alice](https://matrix.to/#/@alice:s)")))
      (should (equal (neoment-room-test-visible s) "hi Alice"))
      (should (memq 'neoment-mention (neoment-room-test-faces s "Alice")))
      (should (equal (get-text-property 3 'neoment-link s) "https://matrix.to/#/@alice:s")))
    (let ((s (neoment-room--style-body "[Me](https://matrix.to/#/@me:s)")))
      (should (memq 'neoment-mention-user (neoment-room-test-faces s "Me"))))
    ;; Mention with underscores
    (should (neoment-room-test-no-face-p
             (neoment-room--style-body "[Foo](https://matrix.to/#/@foo_bar_baz:s)")
             'neoment-italic))
    ;; Spoiler hidden
    (let ((s (neoment-room--style-body "[Spoiler](<the end>)")))
      (should (equal (neoment-room-test-visible s) "Spoiler"))
      (should-not (get-text-property 1 'help-echo s))
      (should (equal (get-text-property 1 'neoment-link s) "the end")))
    (let ((s (neoment-room--style-body "[Spoiler for ending](<The character dies>)")))
      (should (equal (neoment-room-test-visible s) "Spoiler for ending")))
    ;; Plain link
    (let ((s (neoment-room--style-body "see [docs](https://example.org)")))
      (should (equal (neoment-room-test-visible s) "see docs"))
      (should (memq 'neoment-link (neoment-room-test-faces s "docs")))
      (should (equal (get-text-property (string-search "docs" s) 'help-echo s)
                     "https://example.org"))
      (should (eq (get-text-property (string-search "docs" s) 'mouse-face s) 'highlight))
      (should (eq (get-text-property (string-search "docs" s) 'keymap s)
                  neoment-room-link-map)))
    ;; Emoticon keeps its property; link text is still scanned for emphasis.
    (let ((s (neoment-room--style-body "[img: :party:](mxc://s/p) [**b**](https://x)")))
      (should (equal (neoment-room-test-visible s) "img: :party: b"))
      (should (memq 'neoment-emoticon (neoment-room-test-faces s "img")))
      (should (equal (get-text-property 1 'neoment-emoticon s)
                     '(:title ":party:" :url "mxc://s/p")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "b**](")))
      (should (memq 'neoment-link (neoment-room-test-faces s "b**]("))))))

(ert-deftest neoment-room-style-link-destinations ()
  (neoment-room-test
    ;; URL with balanced parentheses
    (let ((s (neoment-room--style-body "[wiki](https://en.wikipedia.org/wiki/Foo_(bar)) end")))
      (should (equal (neoment-room-test-visible s) "wiki end"))
      (should (equal (get-text-property 1 'neoment-link s)
                     "https://en.wikipedia.org/wiki/Foo_(bar)")))
    ;; Spoilers as produced by the converter: parentheses, `>' and newlines
    (dolist (case '(("<span data-mx-spoiler>f(x)</span>" . "f(x)")
                    ("<span data-mx-spoiler>a &gt; b</span>" . "a > b")
                    ("<span data-mx-spoiler>a\\b &lt;c&gt;</span>" . "a\\b <c>")
                    ("<span data-mx-spoiler>secret1<br>more secret</span>"
                     . "secret1\nmore secret")
                    ("<span data-mx-spoiler>so <b>bold</b></span>" . "so bold")))
      (let ((s (neoment-room--style-body (neoment-markdown-from-html (car case)))))
        (should (equal (neoment-room-test-visible s) "Spoiler"))
        (should-not (string-search "\n" (neoment-room-test-visible s)))
        (should (equal (get-text-property 1 'neoment-link s) (cdr case)))))))

(ert-deftest neoment-room-trim-bare-url ()
  (dolist (case '(("https://example.com." . "https://example.com")
                  ("https://example.com)" . "https://example.com")
                  ("https://en.wikipedia.org/wiki/Foo_(bar)"
                   . "https://en.wikipedia.org/wiki/Foo_(bar)")
                  ("https://example.com/a_" . "https://example.com/a")
                  ("https://example.com)." . "https://example.com")
                  ("https://example.com”" . "https://example.com")
                  ("https://example.com»" . "https://example.com")
                  ("https://example.com…" . "https://example.com")
                  ("https://example.com。" . "https://example.com")
                  ("https://x.com/a’" . "https://x.com/a")
                  ("https://example.com！？" . "https://example.com")
                  ("https://a.example/(b))))" . "https://a.example/(b)")))
    (should (equal (neoment-room--trim-bare-url (car case)) (cdr case)))))

(ert-deftest neoment-room-style-bare-urls-unicode-boundaries ()
  (neoment-room-test
    (dolist (body '("“https://example.com”" "«https://example.com»"
                    "see https://example.com…" "see https://example.com。"
                    "https://example.com、 次"
                    "a\N{U+00A0}https://example.com\N{U+00A0}b"
                    "a\N{U+3000}https://example.com\N{U+3000}b"
                    "a\N{U+2009}https://example.com\N{U+2009}b"))
      (should (neoment-room-test-bare-link body "https://example.com")))
    (should (neoment-room-test-bare-link "‘https://x.com/a’" "https://x.com/a"))
    ;; A newline ends the URL whatever the current syntax table says.
    (with-temp-buffer
      (emacs-lisp-mode)
      (dolist (body '("see https://x.com\nnext line" "see https://x.com\fnext"
                      "see https://x.com\rnext" "see https://x.com\tnext"))
        (should (neoment-room-test-bare-link body "https://x.com"))))))

(ert-deftest neoment-room-style-bare-urls-long-runs ()
  "Long runs without whitespace are styled in about linear time."
  (neoment-room-test
    (dolist (body (list (apply #'concat (make-list 8000 "xhttp://"))
                        (concat "`" (apply #'concat (make-list 8000 "http://")) "`")
                        (concat "https://a" (make-string 64000 ?.))
                        (concat "https://a" (make-string 32000 ?\)))))
      (let ((start (float-time)))
        (neoment-room--style-body body)
        (should (< (- (float-time) start) 2.0))))
    ;; The same shapes, small, keep their behavior.
    (should (neoment-room-test-bare-link "xhttp://a,http://b" "http://b"))
    (should (neoment-room-test-bare-link "xhttp://http://a" "http://a"))
    (should-not (neoment-room-test-links (neoment-room--style-body "`http://http://a`")))
    (should (equal (mapcar #'caddr (neoment-room-test-links (neoment-room--style-body "`a`http://b")))
                   '("http://b")))
    (should (neoment-room-test-bare-link "https://a...." "https://a"))
    (should (neoment-room-test-bare-link "https://a))))" "https://a"))))

(defun neoment-room-test-links (string)
  "Return the (START END URL) runs of `neoment-link' in STRING."
  (let ((pos 0) (runs nil))
    (while (< pos (length string))
      (let ((next (next-single-property-change pos 'neoment-link string (length string)))
            (url (get-text-property pos 'neoment-link string)))
        (when url (push (list pos next url) runs))
        (setq pos next)))
    (nreverse runs)))

(defun neoment-room-test-bare-link (body url)
  "Return non-nil when styled BODY links exactly URL to itself, once."
  (let* ((s (neoment-room--style-body body))
         (start (string-search url s)))
    (and start
         (equal (neoment-room-test-visible s) body)
         (equal (neoment-room-test-links s)
                (list (list start (+ start (length url)) url))))))

(ert-deftest neoment-room-style-bare-urls ()
  (neoment-room-test
    ;; Plain URL
    (let ((s (neoment-room--style-body "see https://example.com now")))
      (should (equal (neoment-room-test-visible s) "see https://example.com now"))
      (should (equal (neoment-room-test-links s) '((4 23 "https://example.com"))))
      (dotimes (i (length "https://example.com"))
        (let ((p (+ 4 i)))
          (should (memq 'neoment-link (ensure-list (get-text-property p 'face s))))
          (should (equal (get-text-property p 'help-echo s) "https://example.com"))
          (should (eq (get-text-property p 'mouse-face s) 'highlight))
          (should (eq (get-text-property p 'keymap s) neoment-room-link-map))))
      (should-not (get-text-property 23 'neoment-link s))
      (should-not (get-text-property 3 'neoment-link s))
      (should-not (text-property-any 0 (length s) 'neoment--protected t s))
      (should-not (text-properties-at 0 (get-text-property 4 'neoment-link s))))
    ;; Query and fragment, alone in the body
    (should (neoment-room-test-bare-link "https://example.com/a?b=1&c=2#d"
                                         "https://example.com/a?b=1&c=2#d"))
    (should (neoment-room-test-bare-link "go http://example.com/x" "http://example.com/x"))
    ;; Scheme inside a word, other schemes, nothing after the scheme
    (dolist (body '("xhttps://example.com" "mail mailto:a@b.c or www.example.com"
                    "see https:// now" "HTTPS://EXAMPLE.COM"))
      (should-not (neoment-room-test-links (neoment-room--style-body body))))
    ;; Boundaries
    (should (neoment-room-test-bare-link "see https://example.com." "https://example.com"))
    (should (neoment-room-test-bare-link "(https://example.com)" "https://example.com"))
    (should (neoment-room-test-bare-link "see https://en.wikipedia.org/wiki/Foo_(bar)."
                                         "https://en.wikipedia.org/wiki/Foo_(bar)"))
    (should (neoment-room-test-bare-link "<https://example.com>" "https://example.com"))
    (should (neoment-room-test-bare-link "[see https://example.com]" "https://example.com"))
    ;; Inline code and code blocks
    (let ((s (neoment-room--style-body "run `curl https://example.com` now")))
      (should-not (neoment-room-test-links s))
      (should (memq 'neoment-code (neoment-room-test-faces s "curl https://example.com"))))
    (let ((s (neoment-room--style-body "```\nhttps://example.com\n```")))
      (should-not (neoment-room-test-links s)))
    ;; Markdown links
    (let ((s (neoment-room--style-body "[https://a.example](https://b.example)")))
      (should (equal (neoment-room-test-visible s) "https://a.example"))
      (should (equal (mapcar #'caddr (neoment-room-test-links s)) '("https://b.example"))))
    (let ((s (neoment-room--style-body
              (neoment-markdown-from-html
               "<a href=\"https://example.com\">https://example.com</a>"))))
      (should (equal (neoment-room-test-visible s) "https://example.com"))
      (should (equal (mapcar #'caddr (neoment-room-test-links s)) '("https://example.com"))))
    ;; Emphasis
    (let ((s (neoment-room--style-body "https://example.com/_a_/b")))
      (should (neoment-room-test-no-face-p s 'neoment-italic))
      (should (neoment-room-test-bare-link "https://example.com/_a_/b"
                                           "https://example.com/_a_/b")))
    (let ((s (neoment-room--style-body "**https://example.com**")))
      (should (equal (neoment-room-test-visible s) "https://example.com"))
      (should (memq 'neoment-bold (neoment-room-test-faces s "https")))
      (should (memq 'neoment-link (neoment-room-test-faces s "https")))
      (should (equal (mapcar #'caddr (neoment-room-test-links s)) '("https://example.com")))
      (should-not (get-text-property 0 'neoment-link s)))))

(ert-deftest neoment-room-render-bare-urls ()
  (neoment-room-test
    (let ((orig (neoment-room-test-msg room "$a" "@alice:s" "see https://example.com/q"
                                       (neoment-room-test-ts 9 0 0)
                                       :thread-replies-count 1)))
      (neoment-room-test-msg room "$t" "@bob:s" "https://example.com/a?b=1&c=2#d"
                             (neoment-room-test-ts 9 1 0) :thread-root-id "$a")
      (neoment-room-test-msg room "$b" "@bob:s" "ok" (neoment-room-test-ts 9 2 0)
                             :replying-to (copy-neoment-message orig))
      ;; Thread buffer
      (let* ((text (neoment-room-render "!r:s" "$a"))
             (pos (string-search "https://example.com/a?b" text)))
        (should (equal (get-text-property pos 'neoment-link text)
                       "https://example.com/a?b=1&c=2#d")))
      ;; Reply quote in the room buffer
      (let* ((text (neoment-room-render "!r:s"))
             (pos (string-search "https://example.com/q" text (string-search "┃ see" text))))
        (should (equal (get-text-property pos 'neoment-link text)
                       "https://example.com/q"))))))

(ert-deftest neoment-room-style-fence-info-string ()
  (neoment-room-test
    ;; Only the code is styled when the info string has a space.
    (let ((s (neoment-room--style-body "Some intro text here and more\n```text x\ncode\n```")))
      (should (neoment-room-test-no-face-p (substring s 0 (string-search "\n" s))
                                           'neoment-code))
      (should (memq 'neoment-code (neoment-room-test-faces s "code"))))))

(ert-deftest neoment-room-style-spoiler-edge-cases ()
  (neoment-room-test
    (dolist (case '(("<span data-mx-spoiler>run <code>rm</code> now</span>"
                     "Spoiler" "run rm now")
                    ("<span data-mx-spoiler>see <pre><code>x = 1\ny</code></pre></span>"
                     "Spoiler" "see x = 1\ny")
                    ("<span data-mx-spoiler><code>a &lt; b</code></span>" "Spoiler" "a < b")
                    ("<span data-mx-spoiler>a`b`c</span>" "Spoiler" "a`b`c")
                    ("<span data-mx-spoiler=\"plot [s1]\">secret</span>"
                     "Spoiler for plot (s1)" "secret")
                    ("<span data-mx-spoiler=\"a &quot;b&quot;\nc\">x</span>"
                     "Spoiler for a \"b\" c" "x")
                    ("<span data-mx-spoiler>a <span data-mx-color=\"#f00\">red</span> b</span> end"
                     "Spoiler end" "a red b")))
      (let ((s (neoment-room--style-body (neoment-markdown-from-html (nth 0 case)))))
        (should (equal (neoment-room-test-visible s) (nth 1 case)))
        (should (equal (get-text-property 1 'neoment-link s) (nth 2 case)))))
    ;; An unclosed spoiler is left alone.
    (should (equal (neoment-markdown-from-html "<span data-mx-spoiler>x") "<span data-mx-spoiler>x"))
    ;; Only the converter's escapes are undone.
    (should (equal (neoment-room--link-destination "<C:\\dir\\b x>") "C:\\dir\\b x"))
    (should (equal (neoment-room--link-destination "<a\\>b\\\\c\\nd>") "a>b\\c\nd"))
    (should (equal (neoment-room--link-destination "<abc") "<abc"))))

(ert-deftest neoment-room-style-round-three ()
  (neoment-room-test
    ;; One-character code spans
    (let ((s (neoment-room--style-body "`a` and `b`")))
      (should (equal (neoment-room-test-visible s) "a and b"))
      (should (memq 'neoment-code (neoment-room-test-faces s "b")))
      (should (neoment-room-test-no-face-p (substring s 3 8) 'neoment-code)))
    ;; Backticks in a spoiler don't expose it.
    (dolist (case '(("<span data-mx-spoiler>a`b</span> `c`" "Spoiler c" "a`b")
                    ("<span data-mx-spoiler=\"a`b\">x</span> `c`" "Spoiler for a'b c" "x")
                    ("<span data-mx-spoiler></span>" "Spoiler" "")
                    ("don`t <span data-mx-spoiler>secret</span> won`t"
                     "don`t Spoiler won`t" "secret")))
      (let ((s (neoment-room--style-body (neoment-markdown-from-html (nth 0 case)))))
        (should (equal (neoment-room-test-visible s) (nth 1 case)))
        (should (equal-including-properties
                 (get-text-property (string-search "Spoiler" s) 'neoment-link s)
                 (nth 2 case)))))
    ;; A closing backtick can't be part of a longer run.
    (should (equal (neoment-room-test-visible (neoment-room--style-body "`a``b`")) "a``b"))
    ;; Other links inside code stay code; only spoilers are styled first.
    (let ((s (neoment-room--style-body "`[a](<x>)` `[b](y)`")))
      (should (equal (neoment-room-test-visible s) "[a](<x>) [b](y)")))))

(ert-deftest neoment-room-unload-removes-hooks ()
  (should (functionp 'neoment-room-unload-function))
  (let ((after-load-functions (list #'neoment-room--clear-style-cache-after-load)))
    (unwind-protect
        (progn
          (neoment-room-unload-function)
          (should-not (memq #'neoment-room--clear-style-cache-after-load after-load-functions))
          (should-not (memq #'neoment-room--clear-style-caches
                            (get-variable-watchers 'neoment-room-code-language-modes))))
      (add-variable-watcher 'neoment-room-code-language-modes
                            #'neoment-room--clear-style-caches))))

(ert-deftest neoment-room-style-cache-invalidation ()
  (neoment-room-test
    (let ((body "```foo\n(defun x ())\n```")
          (neoment-room-code-language-modes nil))
      (should (memq 'neoment-code (neoment-room-test-faces (neoment-room--style-body body)
                                                           "(defun")))
      (setq neoment-room-code-language-modes '(("foo" . emacs-lisp-mode)))
      (should (memq 'font-lock-keyword-face
                    (neoment-room-test-faces (neoment-room--style-body body) "defun"))))
    (neoment-room--style-body "**y**")
    (should (> (hash-table-count neoment-room--style-cache) 0))
    (run-hook-with-args 'after-load-functions "x.el")
    (should (zerop (hash-table-count neoment-room--style-cache)))))

(ert-deftest neoment-room-style-body-cache ()
  (neoment-room-test
    (let* ((a (neoment-room--style-body "**x**"))
           (b (neoment-room--style-body "**x**")))
      (should-not (eq a b))
      (should (equal-including-properties a b))
      ;; Changing a returned string doesn't change later results.
      (put-text-property 0 5 'face 'error a)
      (should (memq 'neoment-bold (neoment-room-test-faces (neoment-room--style-body "**x**")
                                                           "x"))))
    (let ((neoment-room--style-cache (make-hash-table :test #'equal)))
      (dotimes (i (1+ neoment-room--style-cache-size))
        (neoment-room--style-body (format "*%d*" i)))
      (should (<= (hash-table-count neoment-room--style-cache)
                  neoment-room--style-cache-size)))))

(ert-deftest neoment-room-style-code-blocks ()
  (neoment-room-test
    ;; Unknown or missing language
    (dolist (open '("```" "```nosuchlanguage"))
      (let ((s (neoment-room--style-body (concat open "\na *b* c\n```"))))
        (should (memq 'neoment-code (neoment-room-test-faces s "a *b* c")))
        (should (neoment-room-test-no-face-p s 'neoment-italic))
        (should (equal (neoment-room-test-visible s)
                       (concat (substring open 3) "\na *b* c\n")))))
    ;; Unclosed block runs to the end, and text after a block is styled.
    (let ((s (neoment-room--style-body "```\n**x**")))
      (should (neoment-room-test-no-face-p s 'neoment-bold)))
    (let ((s (neoment-room--style-body "```\ncode\n```\n**x**")))
      (should (memq 'neoment-bold (neoment-room-test-faces s "x"))))
    ;; The language name is shown in the markup face.
    (let ((s (neoment-room--style-body "```nosuchlanguage\nx\n```")))
      (should (memq 'neoment-markup (neoment-room-test-faces s "nosuchlanguage")))
      (should-not (get-text-property 3 'invisible s)))))

(define-derived-mode neoment-room-test-broken-mode prog-mode "Broken"
  "A mode that fails while fontifying."
  (setq-local font-lock-defaults '(nil))
  (setq-local font-lock-ensure-function (lambda (&rest _) (error "Broken"))))

(ert-deftest neoment-room-style-code-fontification ()
  (neoment-room-test
    (clrhash neoment-room--code-cache)
    ;; Known language
    (let ((s (neoment-room--style-body "```elisp\n(defun f () \"doc\")\n```")))
      (should (memq 'font-lock-keyword-face (neoment-room-test-faces s "defun")))
      (should (seq-some (lambda (f) (memq f '(font-lock-string-face font-lock-doc-face)))
                        (neoment-room-test-faces s "\"doc\"")))
      (should (equal (neoment-room-test-visible s) "elisp\n(defun f () \"doc\")\n")))
    ;; Cache hit: the second render doesn't fontify again.
    (should (gethash '(emacs-lisp-mode . "(defun f () \"doc\")") neoment-room--code-cache))
    (let ((calls 0))
      (advice-add 'font-lock-ensure :before (lambda (&rest _) (cl-incf calls))
                  '((name . neoment-room-test-count)))
      (unwind-protect
          (progn
            (neoment-room--style-body "```elisp\n(defun f () \"doc\")\n```")
            (should (= calls 0))
            (neoment-room--style-body "```elisp\n(defun g () 1)\n```")
            (should (= calls 1)))
        (advice-remove 'font-lock-ensure 'neoment-room-test-count)))
    ;; Erroring mode falls back to the code face.
    (let* ((neoment-room-code-language-modes '(("broken" . neoment-room-test-broken-mode)))
           (s (neoment-room--style-body "```broken\n(defun f ())\n```")))
      (should (memq 'neoment-code (neoment-room-test-faces s "(defun")))
      (should (eq (gethash '(neoment-room-test-broken-mode . "(defun f ())")
                           neoment-room--code-cache)
                  :none)))
    ;; Modes outside the alias table and `auto-mode-alist' are never run.
    (should-not (neoment-room--code-mode "server"))
    (should-not (neoment-room--code-mode "neoment-room"))
    (should (eq (neoment-room--code-mode "ELISP") 'emacs-lisp-mode))
    ;; The cache is capped.
    (let ((neoment-room--code-cache (make-hash-table :test #'equal)))
      (dotimes (i (1+ neoment-room--code-cache-size))
        (neoment-room--fontify-code 'emacs-lisp-mode (format "(f %d)" i)))
      (should (<= (hash-table-count neoment-room--code-cache) neoment-room--code-cache-size)))))

(ert-deftest neoment-room-render-styled-reply ()
  (neoment-room-test
    (let ((orig (neoment-room-test-msg room "$a" "@alice:s" "see **x** here"
                                       (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-msg room "$b" "@bob:s" "ok `y`" (neoment-room-test-ts 9 1 0)
                             :replying-to (copy-neoment-message orig))
      (neoment-room-test-msg room "$c" "@carol:s" "*cap*" (neoment-room-test-ts 9 2 0)
                             :attachment '(:type image :filename "p.png" :mimetype "image/png"))
      (let* ((text (neoment-room-render "!r:s"))
             (quote (string-search "┃ see" text))
             (x (string-search "x" text quote)))
        (should (memq 'neoment-bold (ensure-list (get-text-property x 'face text))))
        (should (memq 'neoment-comment (ensure-list (get-text-property x 'face text))))
        (should (memq 'neoment-code (neoment-room-test-faces text "y`")))
        (should (memq 'neoment-italic (neoment-room-test-faces text "cap")))))))

(ert-deftest neoment-room-render-reply-quote-property ()
  (neoment-room-test
    (let ((orig (neoment-room-test-msg room "$a" "@alice:s" "see [docs](https://example.org)"
                                       (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-msg room "$b" "@bob:s" "my answer" (neoment-room-test-ts 9 1 0)
                             :replying-to (copy-neoment-message orig))
      (let* ((text (neoment-room-render "!r:s"))
             (name (string-search "┃ Alice" text))
             (quote (string-search "┃ see" text))
             (answer (string-search "my answer" text)))
        (should name)
        (should (get-text-property name 'neoment-reply-quote text))
        (should (get-text-property quote 'neoment-reply-quote text))
        (should (get-text-property (string-search "docs" text quote)
                                   'neoment-reply-quote text))
        (should-not (get-text-property answer 'neoment-reply-quote text))))))

;; The quote shows the room's message while it is loaded, not the
;; reply's cached copy.
(ert-deftest neoment-room-render-reply-quote-from-loaded-message ()
  (neoment-room-test
    (neoment-room-test-msg room "$orig" "@alice:s" "new" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$b" "@bob:s" "ok" (neoment-room-test-ts 9 1 0)
                           :replying-to (neoment-message--create
                                         :id "$orig" :sender "@alice:s" :content "old"))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (member "┃ new" lines))
      (should-not (member "┃ old" lines)))
    ;; Once the room no longer stores $orig, the cached copy is shown.
    (remhash "$orig" (neoment-room-messages room))
    (should (member "┃ old" (neoment-room-test-displayed "!r:s")))))

;;;; 5.2 Mode

(defun neoment-room-test-buffer ()
  "Return a rendered buffer for !r:s."
  (let ((buffer (generate-new-buffer "neoment-room-test")))
    (neoment-room--setup-buffer buffer "!r:s")
    (with-current-buffer buffer (neoment-room-render-buffer))
    buffer))

(ert-deftest neoment-room-mode-basics ()
  (neoment-room-test
    (setf (neoment-room-topic room) "Daily chat")
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 12 44))
    (should (equal (neoment-room-buffer-name "!r:s") "*neoment-room: dev*"))
    (should (equal (neoment-room-thread-buffer-name "!r:s" "Alice")
                   "*neoment-thread: Alice in dev*"))
    (should (equal (neoment-room-thread-buffer-name "!r:s" nil)
                   "*neoment-thread: unknown author in dev*"))
    (should (equal (neoment-room-thread-buffer-name "!r:s" "")
                   "*neoment-thread: unknown author in dev*"))
    (let ((buffer (generate-new-buffer "x")))
      (neoment-room--setup-buffer buffer "!r:s")
      (with-current-buffer buffer
        (should (equal (buffer-string) "Loading..."))
        (should visual-line-mode)
        (should hl-line-mode)
        (should (equal (neoment-room--header-line) "dev - Daily chat"))
        (setq neoment--thread-root-id "$a")
        (should (equal (neoment-room--header-line) "🧵 Thread in dev")))
      (kill-buffer buffer))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "hi")
        (should (equal (filter-buffer-substring (line-beginning-position)
                                                (line-end-position))
                       "hi"))
        (should (equal (filter-buffer-substring (point-min) (point-max)) "hi")))
      (kill-buffer buffer))))

(ert-deftest neoment-room-copy-leaves-out-margin ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 12 44))
    (neoment-room-test-msg room "$b" "@bob:s" "one\ntwo" (neoment-room-test-ts 9 13 0))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "hi")
        (should (equal (filter-buffer-substring (line-beginning-position) (line-end-position))
                       "hi"))
        (search-forward "one")
        (let ((beg (line-beginning-position)))
          (forward-line 1)
          (should (equal (filter-buffer-substring beg (line-end-position)) "one\ntwo"))))
      (kill-buffer buffer))))

;;;; 5.3 Stable re-render

(ert-deftest neoment-room-stable-rerender ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "first" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$2" "@bob:s" "second message" (neoment-room-test-ts 9 5 0))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "second m")
        (let ((col (current-column)))
          ;; New message below.
          (neoment-room-test-msg room "$3" "@carol:s" "third" (neoment-room-test-ts 9 10 0))
          (neoment-room-render-buffer)
          (should (looking-at "essage"))
          (should (= (current-column) col))
          ;; New message above.
          (neoment-room-test-msg room "$0" "@carol:s" "zero\nmore" (neoment-room-test-ts 8 0 0))
          (neoment-room-render-buffer)
          (should (looking-at "essage"))
          (should (equal (get-text-property (point) 'neoment-message) "$2"))))
      (kill-buffer buffer))))

(defun neoment-room-test-edit-under-point (edits &optional sender clamped)
  "Check that point stays on $a, from SENDER, after each edit of EDITS.
Each edit is (ID BODY TS SENDER).  Point starts at \"first m|essage\";
unless CLAMPED, also check that this offset is kept, so each BODY
must start with \"first message\".  Return the final buffer text."
  (neoment-room-test
    (neoment-room-test-handle-msg room "$a" "first message" 1000 sender)
    (neoment-room-test-handle-msg room "$b" "second" 2000)
    (let ((buffer (neoment-room-test-buffer)))
      (unwind-protect
          (with-current-buffer buffer
            (goto-char (point-min))
            (search-forward "first m")
            (pcase-dolist (`(,id ,body ,ts ,editor) edits)
              (neoment-events-handle
               room (neoment-room-test-edit-event
                     id (copy-sequence "$a") "m.text" body ts editor))
              (neoment-room-render-buffer)
              (should-not (= (point) (point-max)))
              (should (equal (get-text-property (point) 'neoment-message) "$a"))
              (unless clamped
                (should (looking-at "essage"))))
            (buffer-substring-no-properties (point-min) (point-max)))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-stable-rerender-edit-by-other ()
  ;; Issue #231: an edit of the message under point kept point on it.
  (should (string-search "first message edited"
                         (neoment-room-test-edit-under-point
                          '(("$e" "first message edited" 3000 "@bob:s"))))))

(ert-deftest neoment-room-stable-rerender-own-edit ()
  (should (string-search "first message mine"
                         (neoment-room-test-edit-under-point
                          '(("$e" "first message mine" 3000 "@me:s"))
                          "@me:s"))))

(ert-deftest neoment-room-stable-rerender-edit-again ()
  (should (string-search "first message v2"
                         (neoment-room-test-edit-under-point
                          '(("$e1" "first message v1" 3000 "@bob:s")
                            ("$e2" "first message v2" 4000 "@bob:s"))))))

(ert-deftest neoment-room-stable-rerender-edit-shorter ()
  ;; An edit shorter than point's offset clamps point, still on $a.
  (should (string-search "fi"
                         (neoment-room-test-edit-under-point
                          '(("$e" "fi" 3000 "@bob:s"))
                          nil t))))

;;;; Missing messages

(defconst neoment-room-test-gap-text
  "Messages are missing here. Press RET here to load them.")

(defun neoment-room-test-gap (room ts &rest props)
  "Add to ROOM a gap before TS that stopped loading, with PROPS."
  (let ((gap (apply #'neoment-gap--create
                    (append props (list :from "g1" :to "s1" :ts ts :state 'stopped)))))
    (setf (neoment-room-gaps room) (append (neoment-room-gaps room) (list gap)))
    gap))

(defun neoment-room-test-lines (&optional thread)
  "Return the rendered lines of !r:s (THREAD), trimmed, without margins."
  (mapcar (lambda (line) (string-trim (string-trim line "[^[:print:]]")))
          (split-string (neoment-room-test-plain "!r:s" thread) "\n")))

(defun neoment-room-test-goto (text)
  "Move to the start of the first line with TEXT."
  (goto-char (point-min))
  (search-forward text)
  (forward-line 0))

(ert-deftest neoment-room-gap-line-place ()
  (neoment-room-test
    (setf (neoment-room-power-levels room) nil)
    ;; An empty timeline.
    (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0))))
      (should (equal (neoment-room-test-lines) (list neoment-room-test-gap-text)))
      ;; Between two messages, and while it loads.
      (neoment-room-test-msg room "$1" "@alice:s" "one" (neoment-room-test-ts 8 0 0))
      (neoment-room-test-msg room "$2" "@bob:s" "two" (neoment-room-test-ts 9 0 0))
      (should (equal (cdr (neoment-room-test-lines))
                     (list "one" neoment-room-test-gap-text "two")))
      (dolist (state '(pending loading))
        (setf (neoment-gap-state gap) state)
        (should (equal (nth 2 (neoment-room-test-lines)) "Loading missing messages...")))
      (setf (neoment-gap-state gap) 'stopped)
      ;; After the last message.
      (setf (neoment-gap-ts gap) (neoment-room-test-ts 9 30 0))
      (should (equal (cdr (neoment-room-test-lines))
                     (list "one" "two" neoment-room-test-gap-text)))
      ;; Two gaps, before the first message and next to each other.
      (setf (neoment-gap-ts gap) 0)
      (neoment-room-test-gap room 1 :state 'loading)
      (should (equal (cdr (neoment-room-test-lines))
                     (list neoment-room-test-gap-text "Loading missing messages..."
                           "one" "two"))))))

(ert-deftest neoment-room-gap-line-date-and-unread-marker ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "monday" (neoment-room-test-ts 9 0 0 23))
    (neoment-room-test-msg room "$5" "@bob:s" "wednesday" (neoment-room-test-ts 9 0 0 25))
    (setf (neoment-room-fully-read room) "$1")
    (neoment-room-test-gap room (neoment-room-test-ts 9 0 0 25))
    (cl-flet ((kinds ()
                (mapcar (lambda (line)
                          (cond ((string-search "New messages" line) 'marker)
                                ((string-match "\\(Mon\\|Tues\\|Wednes\\)day " line)
                                 (match-string 0 line))
                                (t line)))
                        (neoment-room-test-lines))))
      (should (equal (kinds) `("Monday " "monday" marker "Wednesday "
                               ,neoment-room-test-gap-text "wednesday")))
      ;; Filled with messages of Tuesday.
      (setf (neoment-room-gaps room) nil)
      (neoment-room-test-msg room "$2" "@alice:s" "a" (neoment-room-test-ts 9 0 0 24))
      (neoment-room-test-msg room "$3" "@bob:s" "b" (neoment-room-test-ts 9 1 0 24))
      (should (equal (kinds) '("Monday " "monday" marker "Tuesday " "a" "b"
                               "Wednesday " "wednesday"))))))

(ert-deftest neoment-room-gap-line-thread ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$t" "@bob:s" "reply" (neoment-room-test-ts 9 5 0)
                           :thread-root-id "$a")
    ;; Older than the root: the root is the first message after it.
    (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0))))
      (should-not (member neoment-room-test-gap-text (neoment-room-test-lines "$a")))
      (should (member neoment-room-test-gap-text (neoment-room-test-lines)))
      (setf (neoment-gap-ts gap) (neoment-room-test-ts 9 5 0))
      (should (equal (cdr (neoment-room-test-lines "$a"))
                     (list "root" neoment-room-test-gap-text "reply"))))))

(defun neoment-room-test-ret ()
  "Run the command of RET at point."
  (call-interactively (key-binding (kbd "RET"))))

(ert-deftest neoment-room-gap-line-ret-and-copy ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "one" (neoment-room-test-ts 8 0 0))
    ;; The keymap of a pin notice must not win on the line after it.
    (neoment-room-test-msg room "$p" "@alice:s" "Alice pinned a message"
                           (neoment-room-test-ts 8 1 0) :is-state t :pinned-id "$1")
    (neoment-room-test-msg room "$2" "@bob:s" "two" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-prev-batch room) "h1")
    (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0)))
          (buffer (neoment-room-test-buffer))
          (composed 0))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer buffer)
            (cl-letf (((symbol-function 'neoment-room-compose)
                       (lambda () (interactive) (cl-incf composed))))
              (should-not (string-search "missing" (filter-buffer-substring
                                                    (point-min) (point-max))))
              (setq neoment-test--requests nil)
              (neoment-room-test-goto "missing here")
              (neoment-room-test-ret)
              (should (eq (neoment-gap-state gap) 'loading))
              (should (= 1 (length neoment-test--requests)))
              ;; Again, from the end of the line.
              (end-of-line)
              (neoment-room-test-ret)
              (should (neoment-test-message-p "Already loading"))
              (should (= 1 (length neoment-test--requests)))
              (should (zerop composed))
              ;; The next line composes, as any message.
              (forward-line 1)
              (neoment-room-test-ret)
              (should (= 1 composed))
              ;; A failure is shown, and RET works again.
              (funcall (plist-get (car neoment-test--requests) :callback)
                       '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Slow down")))
              (should (neoment-test-message-p
                       (concat "Error loading missing messages: "
                               (neoment-http-error-message
                                '(:status 429 :errcode "M_LIMIT_EXCEEDED"
                                          :error "Slow down")))))
              ;; At the end of the buffer.
              (setf (neoment-gap-ts gap) (neoment-room-test-ts 9 30 0))
              (neoment-room-render-buffer)
              (goto-char (point-max))
              (neoment-room-test-ret)
              (should (= 1 composed))
              (should (eq (neoment-gap-state gap) 'loading))))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-gap-line-keeps-point ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "one" (neoment-room-test-ts 9 0 0 23))
    (neoment-room-test-msg room "$9" "@bob:s" "nine" (neoment-room-test-ts 9 0 0 24))
    (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0 24)))
          (buffer (neoment-room-test-buffer)))
      (unwind-protect
          (with-current-buffer buffer
            (neoment-room-test-goto "missing here")
            (setf (neoment-gap-state gap) 'loading)
            (neoment-room-render-buffer)
            (should (looking-at "Loading missing"))
            ;; The line moves above the date separator between them.
            (neoment-room-test-msg room "$2" "@bob:s" "two" (neoment-room-test-ts 10 0 0 23))
            (setf (neoment-gap-ts gap) (neoment-room-test-ts 10 0 0 23)
                  (neoment-gap-state gap) 'stopped)
            (neoment-room-render-buffer)
            (should (looking-at "Messages are missing"))
            ;; Filled: point is on what follows $1.
            (setf (neoment-room-gaps room) nil)
            (neoment-room-render-buffer)
            (should (equal (get-text-property (point) 'neoment-message) "$2")))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-inserted-messages-keep-positions ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "one" (neoment-room-test-ts 9 0 0 23))
    (neoment-room-test-msg room "$8" "@bob:s" "eight" (neoment-room-test-ts 9 0 0 25))
    (neoment-room-test-msg room "$9" "@bob:s" "nine" (neoment-room-test-ts 9 1 0 25))
    (setf (neoment-room-typing room) '("@bob:s"))
    (let ((buffer (neoment-room-test-buffer))
          (count 0))
      (unwind-protect
          (save-window-excursion
            (delete-other-windows)
            (switch-to-buffer buffer)
            (let ((other (split-window)))
              (cl-flet ((insert-above (&optional day)
                          (cl-incf count)
                          (dotimes (i 3)
                            (neoment-room-test-msg
                             room (format "$new%d.%d" count i) "@carol:s" "new\nlines"
                             (+ (neoment-room-test-ts 9 0 0 (or day 24)) (* 10 count) i)))
                          (neoment-room-render-buffer)))
                ;; On a message; the other window on the typing line, and
                ;; starting at a message.
                (goto-char (point-min))
                (search-forward "eigh")
                (let ((start (save-excursion (neoment-room-test-goto "eight") (point)))
                      (typing (save-excursion (goto-char (point-min))
                                              (search-forward "Typing: "))))
                  (set-window-start other start)
                  (set-window-point other typing))
                (insert-above)
                (should (looking-at "t$"))
                (should (equal (get-text-property (window-start other) 'neoment-message)
                               "$8"))
                (save-excursion
                  (goto-char (window-point other))
                  (should (looking-at "Bob$"))
                  (should (looking-back "Typing: " (line-beginning-position))))
                ;; A window that starts at the typing line.
                (set-window-start other (save-excursion (neoment-room-test-goto "Typing: ")
                                                        (point)))
                (insert-above)
                (should (string-prefix-p
                         "Typing: " (save-excursion
                                      (goto-char (window-start other))
                                      (buffer-substring (point) (line-end-position)))))
                ;; A date separator.
                (neoment-room-test-goto "Wednesday")
                (insert-above 22)
                (should (looking-at ".*Wednesday"))
                ;; The end of the typing line, then of the last message.
                (goto-char (point-max))
                (insert-above)
                (should (eobp))
                (setf (neoment-room-typing room) nil)
                (neoment-room-render-buffer)
                (should (eobp))
                (should (= (char-before) ?e))
                (insert-above)
                (should (eobp))
                ;; It stays at the end of that message when others follow.
                (neoment-room-test-msg room "$99" "@carol:s" "last"
                                       (neoment-room-test-ts 10 0 0 25))
                (neoment-room-render-buffer)
                (should (looking-back "nine" (line-beginning-position)))
                (should (eolp)))))
        (kill-buffer buffer)))))

;;;; Hiding and copying markup

(defun neoment-room-test-visible-line ()
  "Return the current line as a window shows it.
That is its margin string, then its text without invisible characters."
  (let ((result nil))
    (dotimes (i (- (line-end-position) (line-beginning-position)))
      (let ((pos (+ (line-beginning-position) i)))
        (unless (invisible-p pos)
          (push (buffer-substring pos (1+ pos)) result))))
    (neoment-test-display (apply #'concat (nreverse result)))))

(ert-deftest neoment-room-hide-markup ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "**this**" (neoment-room-test-ts 9 12 44))
    (neoment-room-test-msg room "$b" "@bob:s" "[Alice](https://matrix.to/#/@alice:s)"
                           (neoment-room-test-ts 9 13 0))
    (neoment-room-test-msg room "$c" "@carol:s" "```elisp\n(car x)\n```"
                           (neoment-room-test-ts 9 14 0))
    (let ((neoment-room-hide-markup t)
          (buffer nil))
      (setq buffer (neoment-room-test-buffer))
      (with-current-buffer buffer
        (cl-flet ((pos-of (s) (save-excursion (goto-char (point-min)) (search-forward s)
                                              (match-beginning 0)))
                  (line-of (s) (save-excursion (goto-char (point-min)) (search-forward s)
                                               (neoment-room-test-visible-line))))
          ;; Default display
          (should (equal (line-of "**this") "09:12:44               Alice this"))
          (should (memq 'neoment-bold (ensure-list (get-text-property (pos-of "this*") 'face))))
          (should (invisible-p (pos-of "**this")))
          (should (equal (line-of "[Alice]") "09:13:00                 Bob Alice"))
          (should (invisible-p (pos-of "](https")))
          (should (invisible-p (pos-of "matrix.to")))
          ;; Code fence display
          (should (equal (line-of "```elisp") "09:14:00               Carol elisp"))
          (should-not (invisible-p (pos-of "elisp")))
          (should (equal (line-of "(car x)") "(car x)"))
          (should (equal (save-excursion (goto-char (pos-of "(car x)")) (forward-line 1)
                                         (neoment-room-test-visible-line))
                         ""))
          ;; Markup shown
          (setq neoment-room-hide-markup nil)
          (revert-buffer)
          (should (equal (line-of "**this") "09:12:44               Alice **this**"))
          (should-not (invisible-p (pos-of "**this")))
          (should (memq 'neoment-markup (ensure-list (get-text-property (pos-of "**this") 'face))))
          (should-not (invisible-p (pos-of "](https")))
          (should-not (invisible-p (pos-of "```elisp")))
          ;; And hidden again
          (setq neoment-room-hide-markup t)
          (revert-buffer)
          (should (invisible-p (pos-of "**this")))))
      (kill-buffer buffer))))

(ert-deftest neoment-room-copy-keeps-markdown ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "**this**" (neoment-room-test-ts 9 12 44))
    (neoment-room-test-msg room "$b" "@bob:s" "[Alice](https://matrix.to/#/@alice:s)"
                           (neoment-room-test-ts 9 13 0))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (cl-flet ((copy-line (s) (save-excursion
                                   (goto-char (point-min)) (search-forward s)
                                   (filter-buffer-substring (line-beginning-position)
                                                            (line-end-position)))))
          ;; Copy a bold message
          (should (equal (copy-line "**this") "**this**"))
          ;; Copy a mention
          (should (equal (copy-line "[Alice]") "[Alice](https://matrix.to/#/@alice:s)")))
        ;; The cursor keeps its message and offset across a re-render.
        (goto-char (point-min))
        (search-forward "**th")
        (should (looking-at "is\\*\\*"))
        (neoment-room-test-msg room "$0" "@carol:s" "*zero*\nmore" (neoment-room-test-ts 8 0 0))
        (neoment-room-render-buffer)
        (should (looking-at "is\\*\\*"))
        (should (equal (get-text-property (point) 'neoment-message) "$a")))
      (kill-buffer buffer))))

;;;; 5.4 History and opening

(ert-deftest neoment-room-history-pagination ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (let ((calls 0))
      (neoment-test-with-http
          (lambda (args)
            (cl-incf calls)
            (if (= calls 1)
                '(:ok ((chunk) (end . "e1")))
              `(:ok ((chunk ((type . "m.room.message") (event_id . "$h") (sender . "@alice:s")
                             (origin_server_ts . 5) (content . ((body . "old")))))
                     (state ((type . "m.room.member") (event_id . "$m") (sender . "@me:s")
                             (state_key . "@me:s") (origin_server_ts . 4)
                             (content . ((membership . "leave")))))))))
        (neoment-room-load-more "!r:s")
        (let ((first (car neoment-test--requests))
              (second (cadr neoment-test--requests)))
          (should (equal (plist-get first :query)
                         '((limit . "20") (dir . "b") (from . "s1"))))
          (should (equal (alist-get 'from (plist-get second :query)) "e1")))
        (should (= calls 2))
        (should (eq (neoment-room-prev-batch room) 'end))
        (should (equal (neoment-message-content (neoment-room-get-message room "$h")) "old"))
        ;; History never removes the room.
        (should (neoment-has-room "!r:s"))
        (should (neoment-test-message-p "Loading more messages..."))
        (should (neoment-test-message-p "Messages loaded"))
        (setq neoment-test--messages nil)
        (neoment-room-load-more "!r:s")
        (should (= calls 2))
        (should (equal neoment-test--messages '("[Neoment] No more messages to load"))))
      (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "boom")))
        (setf (neoment-room-prev-batch room) "e2")
        (neoment-room-load-more "!r:s")
        (should (neoment-test-message-p "Error loading more messages: boom"))))))

(ert-deftest neoment-room-history-state-adds-no-message ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-test-with-http
        (lambda (_)
          '(:ok ((chunk ((type . "m.room.member") (event_id . "$bob") (sender . "@bob:s")
                         (state_key . "@bob:s") (origin_server_ts . 5)
                         (content . ((membership . "join")))))
                 (state ((type . "m.room.member") (event_id . "$carol") (sender . "@carol:s")
                         (state_key . "@carol:s") (origin_server_ts . 4)
                         (content . ((membership . "join")))))
                 (end . "e1"))))
      (neoment-room-load-history "!r:s"))
    (should (string-prefix-p "Membership: "
                             (neoment-message-content (neoment-room-get-message room "$bob"))))
    (should-not (neoment-room-get-message room "$carol"))
    (should-not (seq-find (lambda (m) (string-search "carol" (neoment-message-content m)))
                          (hash-table-values (neoment-room-messages room))))))

(ert-deftest neoment-room-history-skips-failing-event ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (let ((debug-on-error nil)
          (handle (symbol-function 'neoment-events-handle)))
      (cl-letf (((symbol-function 'neoment-events-handle)
                 (lambda (room event &optional is-history)
                   (if (equal (alist-get 'event_id event) "$bad")
                       (error "Boom")
                     (funcall handle room event is-history)))))
        (neoment-test-with-http
            (lambda (_)
              `(:ok ((chunk ,(neoment-test-event
                              "m.room.message" :id "$b" :ts 30
                              :content '((msgtype . "m.text") (body . "b")))
                            ,(neoment-test-event
                              "m.room.message" :id "$bad" :ts 20
                              :content '((msgtype . "m.text") (body . "bad")))
                            ,(neoment-test-event
                              "m.room.message" :id "$a" :ts 10
                              :content '((msgtype . "m.text") (body . "a"))))
                     (end . "e1"))))
          (neoment-room-load-history "!r:s"))))
    (should (neoment-room-get-message room "$a"))
    (should (neoment-room-get-message room "$b"))
    (should-not (neoment-room-get-message room "$bad"))
    (let ((skips (seq-filter
                  (lambda (m)
                    (string-prefix-p "[Neoment] Skipped an event in !r:s" m))
                  neoment-test--messages)))
      (should (= 1 (length skips)))
      (should (eq (neoment-test-message-level (car skips)) 'warn)))))

(ert-deftest neoment-room-history-state-names-chunk-senders ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    ;; Erin's name is known only from the state of the page.
    (should-not (neoment-has-display-name "@erin:s"))
    (neoment-test-with-http
        (lambda (_)
          '(:ok ((chunk ((type . "m.room.name") (event_id . "$n") (sender . "@erin:s")
                         (state_key . "") (origin_server_ts . 5)
                         (content . ((name . "X")))))
                 (state ((type . "m.room.member") (event_id . "$erin") (sender . "@erin:s")
                         (state_key . "@erin:s") (origin_server_ts . 4)
                         (content . ((membership . "join") (displayname . "Erin")))))
                 (end . "e1"))))
      (neoment-room-load-history "!r:s"))
    (should (equal (neoment-message-content (neoment-room-get-message room "$n"))
                   "Erin set the room name to X"))))

;;;; Late history pages (#336)

(defun neoment-room-test-history-event (id body ts)
  "Return a message event ID with BODY at TS, as a history page holds it."
  (neoment-test-event "m.room.message" :id id :ts ts
                      :content `((msgtype . "m.text") (body . ,body))))

(defun neoment-room-test-answer-messages (index end &rest events)
  "Answer the captured `/messages' request INDEX, from 0, with a page.
The page ends at END and holds EVENTS."
  (funcall (plist-get (nth index (neoment-test-requests-to "/messages")) :callback)
           `(:ok ((chunk . ,events) (end . ,end)))))

(ert-deftest neoment-room-history-late-page-after-close ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (let (result)
      (neoment-room-load-history "!r:s" (lambda (r) (setq result r)))
      (neoment-room-set-tracked room nil)
      (neoment-room-test-answer-messages
       0 "t1" (neoment-room-test-history-event "$old" "old" 5))
      (should-not (neoment-room-prev-batch room))
      (should-not (neoment-room-get-message room "$old"))
      (should (equal result '(:ok nil))))))

(ert-deftest neoment-room-history-late-page-after-close-and-reopen ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room-load-history "!r:s")
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (neoment-room-load-history "!r:s")
    (should (= (length (neoment-test-requests-to "/messages")) 2))
    (neoment-room-test-answer-messages
     0 "t1" (neoment-room-test-history-event "$old" "old" 5))
    (should-not (neoment-room-prev-batch room))
    (should-not (neoment-room-get-message room "$old"))
    (neoment-room-test-answer-messages
     1 "t2" (neoment-room-test-history-event "$new" "new" 50))
    (should (equal (neoment-room-prev-batch room) "t2"))
    (should (neoment-room-get-message room "$new"))))

(ert-deftest neoment-room-history-late-empty-page-no-refetch ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room-load-history "!r:s")
    (neoment-room-set-tracked room nil)
    (neoment-room-test-answer-messages 0 "t1")
    (should (= (length (neoment-test-requests-to "/messages")) 1))
    (should-not (neoment-room-prev-batch room))))

(ert-deftest neoment-room-history-page-kept-while-tracked ()
  ;; The room stays tracked, as next to a thread buffer: the token is
  ;; kept, so the page still answers it.
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room-load-history "!r:s")
    (neoment-room-set-tracked room t)
    (neoment-room-test-answer-messages
     0 "t1" (neoment-room-test-history-event "$old" "old" 5))
    (should (equal (neoment-room-prev-batch room) "t1"))
    (should (neoment-room-get-message room "$old"))))

(ert-deftest neoment-room-history-late-page-reopen-starts-from-sync ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room-set-tracked room nil)
    (save-window-excursion
      (kill-buffer (neoment-room-open "!r:s"))
      (should-not (neoment-room-is-tracked room))
      (neoment-room-test-answer-messages
       0 "t1" (neoment-room-test-history-event "$old" "old" 5))
      (should-not (neoment-room-prev-batch room))
      (let ((buffer (neoment-room-open "!r:s")))
        (unwind-protect
            (let ((requests (neoment-test-requests-to "/messages")))
              (should (= (length requests) 2))
              (should (equal (alist-get 'from (plist-get (nth 1 requests) :query))
                             "s1")))
          (kill-buffer buffer))))))

(ert-deftest neoment-room-open-and-kill ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "old" 1)
    (neoment-room-set-tracked room nil)
    (let (buffer)
      (neoment-test-with-http
          (lambda (args)
            (if (string-suffix-p "/joined_members" (plist-get args :url))
                '(:ok ((joined (@new:s (display_name . "Newbie")))))
              'pending))
        (save-window-excursion
          (setq buffer (neoment-room-open "!r:s"))
          (should (equal (buffer-name buffer) "*neoment-room: dev*"))
          (should (neoment-room-is-tracked room))
          (should (zerop (hash-table-count (neoment-room-messages room))))
          (should (seq-find (lambda (u) (string-suffix-p "/messages" u)) (neoment-test-request-urls)))
          (should (neoment-room-is-member-p "!r:s" "@new:s"))
          (should (equal (neoment-display-name "@new:s" "!r:s") "Newbie"))
          (should (eq (neoment-room-open "!r:s") buffer))))
      (neoment-room-test-msg room "$2" "@alice:s" "a" 2)
      (neoment-room-test-msg room "$3" "@alice:s" "b" 3)
      (kill-buffer buffer)
      (should-not (neoment-room-is-tracked room))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$3"))))))

(ert-deftest neoment-room-fetched-member-name-beats-history ()
  ;; Names from joined_members are current, so history can't replace them.
  (neoment-room-test
    (neoment-test-with-http
        (lambda (_) '(:ok ((joined (@new:s (display_name . "Newbie"))))))
      (neoment-room--fetch-members "!r:s"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.member" :ts 100 :sender "@new:s"
                                    :state-key "@new:s"
                                    :content '((membership . "join") (displayname . "Oldie"))))
     t)
    (should (equal (neoment-display-name "@new:s" "!r:s") "Newbie"))))

(ert-deftest neoment-room-sync-replaces-fetched-member-name ()
  (neoment-room-test
    (neoment-test-with-http
        (lambda (_) '(:ok ((joined (@new:s (display_name . "Newbie"))))))
      (neoment-room--fetch-members "!r:s"))
    (neoment-events-handle
     room (neoment-test-event "m.room.member" :ts 100 :sender "@new:s" :state-key "@new:s"
                              :content '((membership . "join") (displayname . "Renamed"))))
    (should (equal (neoment-display-name "@new:s" "!r:s") "Renamed"))))

;; joined_members is current for the room: it replaces a history name (#35).
(ert-deftest neoment-room-joined-members-replaces-history-name ()
  (neoment-room-test
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.member" :ts 100 :sender "@bob:s"
                                    :state-key "@bob:s"
                                    :content '((membership . "join") (displayname . "Bob1"))))
     t)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob1"))
    (neoment-test-with-http
        (lambda (_) '(:ok ((joined (@bob:s (display_name . "Bob2"))))))
      (neoment-room--fetch-members "!r:s"))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob2"))))

;; A live rename that arrives while joined_members is in flight is
;; newer than the response and is kept (#35 review).
(ert-deftest neoment-room-joined-members-keeps-live-rename-in-flight ()
  (neoment-room-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.member" :ts 100 :sender "@bob:s"
                                 :state-key "@bob:s"
                                 :content '((membership . "join") (displayname . "Bob1"))))
    (let (callback)
      (neoment-test-with-http (lambda (_) 'pending)
        (neoment-room--fetch-members "!r:s")
        (setq callback (plist-get (car (last neoment-test--requests)) :callback)))
      (neoment-events-handle room (neoment-test-event
                                   "m.room.member" :ts (+ (neoment--now-ms) 1000)
                                   :sender "@bob:s" :state-key "@bob:s"
                                   :content '((membership . "join") (displayname . "Bob2"))))
      (funcall callback '(:ok ((joined (@bob:s (display_name . "Bob1"))
                                       (@new:s (display_name . "Newbie")))))))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob2"))
    (should (equal (neoment-display-name "@new:s" "!r:s") "Newbie"))))

;; The timeline margin uses the sender's name in the room (#35).
(ert-deftest neoment-room-timeline-uses-room-name ()
  (neoment-room-test
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob A")
    (neoment-test-set-member-name "!b:s" "@bob:s" "Bob B" 5)
    (neoment-room-test-msg room "$1" "@bob:s" "hi" (neoment-room-test-ts 9 0 0))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (seq-find (lambda (l) (string-search "Bob A hi" l)) lines))
      (should-not (seq-find (lambda (l) (string-search "Bob B" l)) lines)))))

(ert-deftest neoment-room-open-same-display-name ()
  (neoment-room-test
    (setf (neoment-room-name (neoment-get-room "!other:s")) "dev")
    (let (first second)
      (unwind-protect
          (save-window-excursion
            (setq first (neoment-room-open "!r:s")
                  second (neoment-room-open "!other:s"))
            (should-not (eq first second))
            (should (equal (buffer-name first) "*neoment-room: dev*"))
            (should (equal (buffer-name second) "*neoment-room: dev*<2>"))
            (should (equal (buffer-local-value 'neoment--room-id first) "!r:s"))
            (should (equal (buffer-local-value 'neoment--room-id second) "!other:s"))
            (should (eq (neoment-room-open "!r:s") first))
            (should (eq (neoment-room-open "!other:s") second)))
        (dolist (buffer (list first second))
          (when (buffer-live-p buffer) (kill-buffer buffer)))))))

;;;; 5.5 Read marking

(ert-deftest neoment-room-mark-read ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" 1000)
    (setf (neoment-room-last-activity room) '(:timestamp 1000 :event-id "$1" :age 0)
          (neoment-room-unread-activity room) '(:timestamp 1000 :event-id "$1" :age 0)
          (neoment-room-unread room) t)
    (should (neoment-room-unread-p room))
    (neoment-room-mark-read "!r:s")
    (should-not (neoment-room-unread-p room))
    (should (equal (neoment-room-read-receipt room) '(:event-id "$1" :ts 1000 :is-local t :event-ts 1000)))
    (should (equal (neoment-room-fully-read room) "$1"))
    (let ((urls (neoment-test-request-urls)))
      (should-not (seq-find (lambda (u) (string-search "/send/" u)) urls))
      (let ((req (seq-find (lambda (r) (equal (plist-get r :url) "https://hs.example/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread"))
                           neoment-test--requests)))
        (should req)
        (should (eq (plist-get req :method) 'put))
        (should (equal (plist-get req :json) '((unread . :false)))))
      (should (seq-find (lambda (u) (string-suffix-p "/read_markers" u)) urls)))
    (should (equal (plist-get (seq-find (lambda (r) (string-suffix-p "/read_markers" (plist-get r :url)))
                                        neoment-test--requests)
                              :json)
                   '((m.fully_read . "$1") (m.read . "$1"))))
    ;; Nothing to do the second time.
    (let ((n (length neoment-test--requests)))
      (neoment-room-mark-read "!r:s")
      (should (= n (length neoment-test--requests))))))

(ert-deftest neoment-room-mark-read-clear-flag-fails ()
  (neoment-room-test
    (setf (neoment-room-unread room) t)
    (neoment-test-with-http
        (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN")))
      (neoment-room-mark-read "!r:s")
      (should (= (length neoment-test--requests) 1))
      (should (equal (plist-get (car neoment-test--requests) :url) "https://hs.example/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread"))
      (should (neoment-test-message-p "Failed to mark room 'dev' as read: M_FORBIDDEN"))
      ;; The flag stays cleared, so a later update does not retry.
      (should-not (neoment-room-unread room))
      (neoment-room-mark-read "!r:s")
      (should (= (length neoment-test--requests) 1)))))

(defun neoment-room-test-read-markers-requests ()
  "Return the read_markers requests sent so far."
  (seq-filter (lambda (r) (string-suffix-p "/read_markers" (plist-get r :url)))
              neoment-test--requests))

(ert-deftest neoment-room-mark-read-skips-own-and-thread-activity ()
  (neoment-room-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$1" :ts 1000
                              :content '((msgtype . "m.text") (body . "a"))))
    (setf (neoment-room-read-receipt room) '(:event-id "$1" :ts 1000))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$mine" :sender "@me:s" :ts 2000
                              :content '((msgtype . "m.text") (body . "b"))))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$reply" :ts 3000
                              :content '((msgtype . "m.text") (body . "c")
                                         (m.relates_to . ((rel_type . "m.thread")
                                                          (event_id . "$1"))))))
    (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$reply"))
    (neoment-room-mark-read "!r:s")
    (should-not (neoment-room-test-read-markers-requests))))

(ert-deftest neoment-room-mark-read-targets-last-activity ()
  (neoment-room-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$1" :ts 1000
                              :content '((msgtype . "m.text") (body . "a"))))
    (setf (neoment-room-read-receipt room) '(:event-id "$0" :ts 500))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$mine" :sender "@me:s" :ts 2000
                              :content '((msgtype . "m.text") (body . "b"))))
    (should (neoment-room-unread-p room))
    (neoment-room-mark-read "!r:s")
    (should (equal (mapcar (lambda (r) (plist-get r :json))
                           (neoment-room-test-read-markers-requests))
                   '(((m.fully_read . "$mine") (m.read . "$mine")))))
    (should-not (neoment-room-unread-p room))))

;;;; 5.6 Coalesced rendering

(ert-deftest neoment-room-coalesced-rendering ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" 1000)
    (let ((other (neoment-get-room "!o:s"))
          (renders 0)
          (neoment-ui--dirty (make-hash-table :test 'eq))
          (neoment-ui--timer nil)
          buffer other-buffer)
      (setf (neoment-room-name other) "other")
      (neoment-room-set-tracked other t)
      (setq buffer (neoment-room-test-buffer)
            other-buffer (generate-new-buffer "other"))
      (neoment-room--setup-buffer other-buffer "!o:s")
      (with-current-buffer other-buffer (neoment-room-render-buffer))
      (cl-letf (((symbol-function 'run-with-idle-timer) (lambda (&rest _) 'timer))
                ((symbol-function 'neoment-room-mark-read) #'ignore))
        (save-window-excursion
          (switch-to-buffer buffer)
          (let ((other-tick (buffer-modified-tick other-buffer)))
            (add-function :before (symbol-function 'neoment-room-render-buffer)
                          (lambda () (cl-incf renders)) '((name . count)))
            (unwind-protect
                (progn
                  ;; Two syncs change !r:s; one render.
                  (neoment-room-refresh "!r:s")
                  (neoment-room-refresh "!r:s")
                  (neoment-ui-flush)
                  (should (= renders 1))
                  ;; The unchanged room was not touched.
                  (should (= other-tick (buffer-modified-tick other-buffer)))
                  ;; A hidden buffer waits until it is shown.
                  (neoment-room-refresh "!o:s")
                  (neoment-ui-flush)
                  (should (= renders 1))
                  (should (gethash other-buffer neoment-ui--dirty))
                  (switch-to-buffer other-buffer)
                  (neoment-ui--on-window-buffer-change)
                  (should (= renders 2))
                  (should-not (gethash other-buffer neoment-ui--dirty)))
              (remove-function (symbol-function 'neoment-room-render-buffer) 'count)))))
      (kill-buffer buffer)
      (kill-buffer other-buffer))))

;; Issue #70: killing the room buffer drops its cached reply quotes.
(ert-deftest neoment-room-kill-drops-reply-quotes ()
  (neoment-room-test
    (let ((buffer (generate-new-buffer "x")))
      (neoment-room--setup-buffer buffer "!r:s")
      (neoment-events-handle-multiple
       room (list (neoment-test-event
                   "m.room.message" :id "$ra" :ts 10 :sender "@alice:s"
                   :content '((msgtype . "m.text") (body . "answer")
                              (m.relates_to . ((m.in_reply_to
                                                . ((event_id . "$a")))))))
                  (neoment-test-event
                   "m.room.message" :id "$n" :ts 20 :sender "@alice:s"
                   :content '((msgtype . "m.text") (body . "later")))))
      (should (gethash "!r:s $a" neoment-events--reply-cache))
      (kill-buffer buffer)
      (should-not (neoment-room-is-tracked room))
      (should-not (gethash "!r:s $a" neoment-events--reply-cache)))))

;; Issue #71: a thread buffer keeps the room tracked after the room
;; buffer is killed, and the last buffer of the room untracks it.
(defun neoment-room-test--open-room-and-thread (room)
  "Fill ROOM with messages and return (ROOM-BUFFER . THREAD-BUFFER)."
  (let ((buffer (generate-new-buffer "room"))
        (thread (generate-new-buffer "thread")))
    (neoment-room--setup-buffer buffer "!r:s")
    (neoment-room--setup-buffer thread "!r:s" "$a")
    (neoment-events-handle-multiple
     room (list (neoment-test-event
                 "m.room.message" :id "$a" :ts 10 :sender "@alice:s"
                 :content '((msgtype . "m.text") (body . "root")))
                (neoment-test-event
                 "m.room.message" :id "$t" :ts 20 :sender "@bob:s"
                 :content '((msgtype . "m.text") (body . "reply")
                            (m.relates_to . ((rel_type . "m.thread")
                                             (event_id . "$a")))))
                (neoment-test-event
                 "m.room.message" :id "$n" :ts 30 :sender "@alice:s"
                 :content '((msgtype . "m.text") (body . "later")))))
    (cons buffer thread)))

(ert-deftest neoment-room-kill-main-keeps-thread-tracked ()
  (neoment-room-test
    (let* ((buffers (neoment-room-test--open-room-and-thread room))
           (messages (hash-table-count (neoment-room-messages room))))
      (should (> messages 1))
      (should (gethash "$a" (neoment-room-events room)))
      (kill-buffer (car buffers))
      (should (neoment-room-is-tracked room))
      (should (= (hash-table-count (neoment-room-messages room)) messages))
      (should (gethash "$a" (neoment-room-events room)))
      (should (neoment-room-get-message room "$t"))
      (kill-buffer (cdr buffers))
      (should-not (neoment-room-is-tracked room))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$n")))
      (should (zerop (hash-table-count (neoment-room-events room)))))))

(ert-deftest neoment-room-kill-thread-keeps-main-tracked ()
  (neoment-room-test
    (let ((buffers (neoment-room-test--open-room-and-thread room)))
      (kill-buffer (cdr buffers))
      (should (neoment-room-is-tracked room))
      (should (gethash "$a" (neoment-room-events room)))
      (kill-buffer (car buffers))
      (should-not (neoment-room-is-tracked room))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$n"))))))

;; Killing the room buffer refreshes the room list (its "Buffers"
;; section lists open room buffers) even when a thread buffer keeps the
;; room tracked.
(ert-deftest neoment-room-kill-main-with-thread-refreshes-rooms ()
  (neoment-room-test
    (let ((buffers (neoment-room-test--open-room-and-thread room))
          (timers nil)
          (refreshes 0))
      (cl-letf (((symbol-function 'run-at-time)
                 (lambda (_time _repeat function &rest args)
                   (push (cons function args) timers)))
                ((symbol-function 'neoment-rooms-refresh)
                 (lambda () (cl-incf refreshes))))
        (unwind-protect
            (progn
              (kill-buffer (car buffers))
              (should (neoment-room-is-tracked room))
              (dolist (timer timers)
                (apply (car timer) (cdr timer)))
              (should (= refreshes 1)))
          (kill-buffer (car buffers))
          (kill-buffer (cdr buffers)))))))

;; Issue #329: reopening the room buffer next to a live thread buffer
;; shows the messages the room kept instead of loading history again.
(defmacro neoment-room-test-reopen (prev-batch &rest body)
  "Run BODY after killing the room buffer next to its thread buffer.
The room's history token is PREV-BATCH.  BODY runs in a saved window
configuration with `thread' bound to the live thread buffer and
`reopen', a function opening the room again and returning its buffer;
both buffers are killed afterwards."
  (declare (indent 1))
  `(neoment-room-test
     (setf (neoment-client-sync-token neoment--client) "s1")
     (let* ((buffers (neoment-room-test--open-room-and-thread room))
            (thread (cdr buffers))
            (opened nil)
            (reopen (lambda () (setq opened (neoment-room-open "!r:s")))))
       (ignore reopen)
       (setf (neoment-room-prev-batch room) ,prev-batch)
       (kill-buffer (car buffers))
       (should (neoment-room-is-tracked room))
       (save-window-excursion
         (unwind-protect
             (progn ,@body)
           (when (buffer-live-p opened) (kill-buffer opened))
           (kill-buffer thread))))))

(defun neoment-room-test-buffer-text (buffer)
  "Return the text of BUFFER without properties."
  (with-current-buffer buffer (buffer-substring-no-properties (point-min) (point-max))))

(ert-deftest neoment-room-reopen-next-to-thread-shows-kept-messages ()
  (neoment-room-test-reopen "t1"
    (let* ((ready 0)
           (buffer (neoment-room-open "!r:s" (lambda () (cl-incf ready)))))
      (unwind-protect
          (progn
            (should (= ready 1))
            (should-not (neoment-test-requests-to "/messages"))
            (should (neoment-room-test-ids-in (neoment-room-test-buffer-text buffer)
                                              "root" "later"))
            ;; The thread reply is not a room message.
            (should-not (string-match-p "^ reply$" (neoment-room-test-buffer-text buffer)))
            (with-current-buffer buffer (should (= (point) (point-max))))
            (should (= (window-point (get-buffer-window buffer)) (point-max)))
            (should (equal (neoment-room-prev-batch room) "t1"))
            (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$a")
                                              "root" "reply")))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-reopen-next-to-thread-shows-synced-messages ()
  (neoment-room-test-reopen "t1"
    (neoment-sync--process-joined-room
     "!r:s" `((timeline . ((events . (,(neoment-test-event
                                          "m.room.message" :id "$new" :ts 40
                                          :content '((msgtype . "m.text")
                                                     (body . "newer")))))))))
    (let ((buffer (funcall reopen)))
      (should-not (neoment-test-requests-to "/messages"))
      (should (neoment-room-test-ids-in (neoment-room-test-buffer-text buffer)
                                        "root" "later" "newer")))))

(ert-deftest neoment-room-reopen-next-to-thread-whole-history ()
  (neoment-room-test-reopen 'end
    (let ((buffer (funcall reopen)))
      (should (neoment-room-test-ids-in (neoment-room-test-buffer-text buffer)
                                        "root" "later"))
      (neoment-room-load-more "!r:s" buffer)
      (should (neoment-test-message-p "No more messages to load"))
      (should-not (neoment-test-requests-to "/messages")))))

(ert-deftest neoment-room-reopen-next-to-thread-loads-from-kept-token ()
  (neoment-room-test-reopen "t1"
    (let ((buffer (funcall reopen)))
      (neoment-room-load-more "!r:s" buffer)
      (let ((requests (neoment-test-requests-to "/messages")))
        (should (= (length requests) 1))
        (should (equal (alist-get 'from (plist-get (car requests) :query)) "t1")))
      (neoment-room-test-answer-messages
       0 "t0" (neoment-room-test-history-event "$old" "older" 5))
      (should (neoment-room-test-ids-in (neoment-room-test-buffer-text buffer)
                                        "older" "root" "later")))))

(ert-deftest neoment-room-reopen-next-to-thread-keeps-gap ()
  (neoment-room-test-reopen "t1"
    (neoment-sync--process-joined-room
     "!r:s" `((timeline . ((limited . t) (prev_batch . "p1")
                           (events . (,(neoment-test-event
                                         "m.room.message" :id "$new" :ts 40
                                         :content '((msgtype . "m.text")
                                                    (body . "newer")))))))))
    (should (= (length (neoment-room-gaps room)) 1))
    (let* ((buffer (funcall reopen))
           (text (neoment-room-test-buffer-text buffer)))
      (should (= (length (neoment-room-gaps room)) 1))
      (should (string-match-p "issing messages\\|Messages are missing" text))
      (should (neoment-room-test-ids-in text "later" "issing" "newer")))))

(ert-deftest neoment-room-reopen-next-to-thread-keeps-thread-history ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room-test-thread-messages room)
    (setf (neoment-room-prev-batch room) "t1")
    (let ((buffer (generate-new-buffer "room"))
          (thread (generate-new-buffer "thread"))
          (reopened nil))
      (neoment-room--setup-buffer buffer "!r:s")
      (neoment-room--setup-buffer thread "!r:s" "$root")
      (save-window-excursion
        (unwind-protect
            (progn
              (neoment-room--fetch-thread room "$root" nil)
              (neoment-room-test-answer
               "/relations/" (neoment-room-test-thread-page
                              "t2" (neoment-room-test-thread-reply-event
                                    "$r3" (neoment-room-test-ts 9 3 0))))
              (should (equal (plist-get (neoment-room-test-thread-entry room) :next) "t2"))
              (kill-buffer buffer)
              (setq reopened (neoment-room-open "!r:s"))
              (should (equal (plist-get (neoment-room-test-thread-entry room) :next) "t2"))
              (neoment-room--fetch-thread room "$root" nil)
              (should (equal (alist-get 'from (plist-get (car (last neoment-test--requests))
                                                         :query))
                             "t2"))
              (neoment-room-test-answer
               "/relations/" (neoment-room-test-thread-page
                              nil (neoment-room-test-thread-reply-event
                                   "$r0" (neoment-room-test-ts 9 0 30))))
              (should (neoment-room-get-message room "$r0"))
              (should (eq (plist-get (neoment-room-test-thread-entry room) :next) 'end))
              (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$root")
                                                "root" "$r0" "first reply" "second reply"
                                                "$r3")))
          (when (buffer-live-p reopened) (kill-buffer reopened))
          (when (buffer-live-p buffer) (kill-buffer buffer))
          (kill-buffer thread))))))

(ert-deftest neoment-room-open-room-of-thread-opened-alone ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room-set-tracked room nil)
    (save-window-excursion
      (let ((thread (neoment-room-open-thread-buffer "!r:s" "$root"))
            (buffer nil))
        (unwind-protect
            (progn
              (neoment-room-test-answer
               "/relations/" (neoment-room-test-thread-page
                              nil
                              (neoment-room-test-thread-reply-event "$r2" (neoment-room-test-ts 9 2 0))
                              (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0))))
              (neoment-room-test-answer "/event/" `(:ok ,(neoment-room-test-root-event 2)))
              (should (neoment-room-is-tracked room))
              (should-not (neoment-room-prev-batch room))
              (neoment-events-handle-multiple
               room (list (neoment-test-event
                           "m.room.message" :id "$new" :ts (neoment-room-test-ts 12 0 0)
                           :content '((msgtype . "m.text") (body . "newer")))))
              (setq buffer (neoment-room-open "!r:s"))
              (let ((requests (neoment-test-requests-to "/messages")))
                (should (= (length requests) 1))
                (should (equal (alist-get 'from (plist-get (car requests) :query)) "s1")))
              (neoment-room-test-answer
               "/messages" `(:ok ((chunk . (,(neoment-room-test-history-event
                                              "$old" "older" (neoment-room-test-ts 8 0 0))))
                                  (end . "t1"))))
              (should (neoment-message-thread-only (neoment-room-get-message room "$root")))
              (should (neoment-room-get-message room "$r1"))
              (should (neoment-room-test-ids-in (neoment-room-test-buffer-text buffer)
                                                "older" "newer"))
              (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$root")
                                                "root" "$r1" "$r2")))
          (when (buffer-live-p buffer) (kill-buffer buffer))
          (kill-buffer thread))))))

;;;; Quit shows another open room

(defmacro neoment-room-test-with-rooms (names &rest body)
  "Run BODY with room buffers for NAMES bound to the symbols in NAMES.
Each name N gets room !N:s and a room buffer bound to N.  The buffers
are made most recently used in reverse order of NAMES, so the first
name is the most recent.  Network calls, read marking and the kill
hook timers are stubbed; `opened' counts calls to `neoment-room-open'."
  (declare (indent 1))
  `(neoment-room-test
     (let ((opened 0)
           ,@(mapcar (lambda (name) (list name nil)) names))
       ,@(mapcar
          (lambda (name)
            (let ((id (format "!%s:s" name)))
              `(progn
                 (setf (neoment-room-name (neoment-get-room ,id)) ,(symbol-name name))
                 (neoment-room-set-tracked (neoment-get-room ,id) t)
                 (setq ,name (generate-new-buffer ,(symbol-name name)))
                 (neoment-room--setup-buffer ,name ,id))))
          names)
       (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore)
                 ((symbol-function 'run-at-time) #'ignore))
         (add-function :before (symbol-function 'neoment-room-open)
                       (lambda (&rest _) (cl-incf opened)) '((name . count)))
         (unwind-protect
             (save-window-excursion
               (delete-other-windows)
               (dolist (buffer (reverse (list ,@names)))
                 (switch-to-buffer buffer))
               ,@body)
           (remove-function (symbol-function 'neoment-room-open) 'count)
           (dolist (buffer (list ,@names))
             (when (buffer-live-p buffer) (kill-buffer buffer))))))))

(ert-deftest neoment-room-next-buffer-most-recent ()
  (neoment-room-test-with-rooms (a c b)
    (with-current-buffer a
      (should (eq (neoment-room--next-buffer) c)))))

(ert-deftest neoment-room-next-buffer-skips-shown ()
  (neoment-room-test-with-rooms (a c b)
    (set-window-buffer (split-window) c)
    (with-current-buffer a
      (should (eq (neoment-room--next-buffer) b)))))

(ert-deftest neoment-room-next-buffer-all-shown ()
  (neoment-room-test-with-rooms (a c b)
    (set-window-buffer (split-window) c)
    (set-window-buffer (split-window) b)
    (with-current-buffer a
      (should (eq (neoment-room--next-buffer) c)))))

(ert-deftest neoment-room-next-buffer-skips-threads ()
  (neoment-room-test-with-rooms (a b)
    (with-current-buffer b (setq neoment--thread-root-id "$t"))
    (with-current-buffer a
      (should-not (neoment-room--next-buffer)))))

(ert-deftest neoment-room-next-buffer-only-room ()
  (neoment-room-test-with-rooms (a)
    (with-current-buffer a
      (should-not (neoment-room--next-buffer)))))

(ert-deftest neoment-room-quit-shows-next-room ()
  (neoment-room-test-with-rooms (a c b)
    (let ((window (selected-window)))
      (with-current-buffer a (neoment-room-quit))
      (should-not (buffer-live-p a))
      (should (eq (window-buffer window) c))
      (should (eq (selected-window) window))
      (should (= opened 1))
      ;; Rendered, not left at the setup placeholder.
      (should-not (equal (with-current-buffer c (buffer-string)) "Loading...")))))

(ert-deftest neoment-room-quit-skips-shown-rooms ()
  (neoment-room-test-with-rooms (a c b)
    (let ((window (selected-window)))
      (set-window-buffer (split-window) c)
      (with-current-buffer a (neoment-room-quit))
      (should (eq (window-buffer window) b)))))

(ert-deftest neoment-room-quit-all-shown ()
  (neoment-room-test-with-rooms (a c b)
    (let ((window (selected-window))
          (window-c (split-window)))
      (set-window-buffer window-c c)
      (set-window-buffer (split-window) b)
      (with-current-buffer a (neoment-room-quit))
      (should-not (buffer-live-p a))
      (should (eq (window-buffer window) c))
      (should (eq (window-buffer window-c) c)))))

(ert-deftest neoment-room-quit-last-room ()
  (neoment-room-test-with-rooms (a)
    (with-current-buffer a (neoment-room-quit))
    (should-not (buffer-live-p a))
    (should (= opened 0))))

(ert-deftest neoment-room-quit-skips-threads ()
  (neoment-room-test-with-rooms (a b)
    (with-current-buffer b (setq neoment--thread-root-id "$t"))
    (let ((window (selected-window)))
      (with-current-buffer a (neoment-room-quit))
      (should-not (buffer-live-p a))
      (should (= opened 0))
      ;; Emacs's choice stands; the thread buffer B was shown before A.
      (should (eq (window-buffer window) b)))))

(ert-deftest neoment-room-quit-in-thread ()
  (neoment-room-test-with-rooms (a b)
    (with-current-buffer a (setq neoment--thread-root-id "$t"))
    (with-current-buffer a (neoment-room-quit))
    (should-not (buffer-live-p a))
    (should (= opened 0))))

(ert-deftest neoment-room-quit-kill-refused ()
  (neoment-room-test-with-rooms (a b)
    (let ((kill-buffer-query-functions (list #'ignore)))
      (with-current-buffer a (neoment-room-quit)))
    (should (buffer-live-p a))
    (should (= opened 0))))

(ert-deftest neoment-room-quit-window-deleted ()
  (neoment-room-test-with-rooms (a b)
    (split-window)
    (let ((window (selected-window)))
      (set-window-dedicated-p window t)
      (with-current-buffer a (neoment-room-quit))
      (should-not (buffer-live-p a))
      (should-not (window-live-p window))
      (should (= opened 0)))))

(ert-deftest neoment-room-kill-buffer-does-not-show-next-room ()
  (neoment-room-test-with-rooms (a b)
    (kill-buffer a)
    (should-not (buffer-live-p a))
    (should (= opened 0))))

;;;; Send permission

(defun neoment-room-test-read-only (room)
  "Make ROOM require level 50 for messages, with the user at level 0."
  (setf (neoment-room-power-levels room)
        '(:users (("@me:s" . 0)) :users-default nil
          :events nil :events-default 50)))

(defconst neoment-room-test-notice "You do not have permission to post to this room")

(ert-deftest neoment-room-render-read-only-notice ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-read-only room)
    (let* ((text (neoment-room-render "!r:s"))
           (lines (split-string (substring-no-properties text) "\n")))
      (should (equal (last lines 2) (list "" neoment-room-test-notice)))
      ;; Column 0 of the text area: no margin on the notice lines.
      (let ((pos (string-search neoment-room-test-notice text)))
        (should-not (get-text-property pos 'display text))
        (should (eq (get-text-property pos 'face text) 'neoment-comment))
        (should (get-text-property pos 'neoment-decoration text))
        (should (get-text-property (1- pos) 'neoment-decoration text))))))

(ert-deftest neoment-room-render-read-only-notice-before-typing ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-read-only room)
    (setf (neoment-room-typing room) '("@alice:s"))
    (should (equal (last (neoment-room-test-displayed "!r:s") 3)
                   (list "" neoment-room-test-notice "Typing: Alice")))))

(ert-deftest neoment-room-render-typing-leaves-out-current-user ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-typing room) '("@me:s" "@alice:s"))
    (should (equal (car (last (neoment-room-test-displayed "!r:s"))) "Typing: Alice"))
    (setf (neoment-room-typing room) '("@me:s"))
    (should-not (string-search "Typing:" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-render-read-only-notice-goes-on-permission ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-read-only room)
    (should (string-search neoment-room-test-notice (neoment-room-test-plain "!r:s")))
    (should (neoment-events-handle
             room (neoment-test-event "m.room.power_levels" :state-key "" :ts 2000
                                      :content '((events_default . 50)
                                                 (users . ((@me:s . 50)))))))
    (should-not (string-search neoment-room-test-notice
                               (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-render-read-only-notice-not-when-tombstoned ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-read-only room)
    (setf (neoment-room-tombstone room) '(:body "This room has been upgraded"))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (string-search "This room has been upgraded" text))
      (should-not (string-search neoment-room-test-notice text)))))

(ert-deftest neoment-room-render-no-notice-when-allowed ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (should-not (string-search neoment-room-test-notice (neoment-room-test-plain "!r:s")))
    (setf (neoment-room-power-levels room)
          '(:users nil :users-default nil :events nil :events-default nil))
    (should-not (string-search neoment-room-test-notice (neoment-room-test-plain "!r:s")))))

(defmacro neoment-room-test-with-api (handler &rest body)
  "Run BODY with `neoment-api-request' answered by HANDLER.
HANDLER is called with the path and returns the callback's result.
The paths requested are collected in `requests'; refreshed room ids in
`refreshed'."
  (declare (indent 1))
  `(let ((requests nil)
         (refreshed nil))
     (cl-letf (((symbol-function 'neoment-api-request)
                (lambda (_method path &rest args)
                  (push (cons path (plist-get args :query)) requests)
                  (funcall (plist-get args :callback) (funcall ,handler path))))
               ((symbol-function 'neoment-room-refresh)
                (lambda (room-id) (push room-id refreshed))))
       ,@body)))

(defconst neoment-room-test-power-path
  "/_matrix/client/v3/rooms/%21r%3As/state/m.room.power_levels/")

(defconst neoment-room-test-create-path
  "/_matrix/client/v3/rooms/%21r%3As/state/m.room.create/")

(ert-deftest neoment-room-fetch-power-levels-success ()
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (path)
          (if (string-suffix-p "m.room.power_levels/" path)
              '(:ok ((events_default . 50) (users . ((@me:s . 0)))))
            '(:ok ((type . "m.room.create") (sender . "@a:s") (state_key . "")
                   (content . ((room_version . "12")))))))
      (neoment-room--fetch-power-levels "!r:s")
      (should (member (cons neoment-room-test-power-path nil) requests))
      (should (member (cons neoment-room-test-create-path '((format . "event")))
                      requests))
      (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))
      (should (equal (neoment-room-creators room) '("@a:s")))
      (should-not (neoment-room-can-send-p room "m.room.message"))
      (should (member "!r:s" refreshed))
      (should (string-search neoment-room-test-notice (neoment-room-test-plain "!r:s"))))))

(ert-deftest neoment-room-fetch-create-content-only ()
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (path)
          (if (string-suffix-p "m.room.power_levels/" path)
              '(:ok ((events_default . 50)))
            '(:ok ((room_version . "12") (additional_creators "@me:s")))))
      (neoment-room--fetch-power-levels "!r:s")
      (should (equal (neoment-room-creators room) '("@me:s")))
      (should (neoment-room-can-send-p room "m.room.message")))))

(ert-deftest neoment-room-fetch-create-sets-room-type ()
  (neoment-room-test
    (let ((list-refreshes 0))
      (cl-letf (((symbol-function 'neoment-rooms-schedule-refresh)
                 (lambda () (cl-incf list-refreshes))))
        (neoment-room-test-with-api
            (lambda (path)
              (if (string-suffix-p "m.room.power_levels/" path)
                  '(:ok ((events_default . 50)))
                '(:ok ((room_version . "10") (type . "m.space")))))
          (neoment-room--fetch-power-levels "!r:s")
          (should (equal (neoment-room-room-type room) "m.space"))
          (should (neoment-room-is-space "!r:s"))
          (should (= list-refreshes 1)))))))

(ert-deftest neoment-room-fetch-create-sets-room-version ()
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (path)
          (if (string-suffix-p "m.room.power_levels/" path)
              '(:ok ((events_default . 50)))
            '(:ok ((type . "m.room.create") (sender . "@a:s") (state_key . "")
                   (content . ((room_version . "9")))))))
      (neoment-room--fetch-power-levels "!r:s")
      (should (equal (neoment-room-room-version room) "9")))))

(defun neoment-room-test-fetch-create-refreshes (content)
  "Return how often !r:s is refreshed when opening it fetches CONTENT.
CONTENT is that of the fetched `m.room.create' event."
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (path)
          (if (string-suffix-p "m.room.power_levels/" path)
              '(:ok ((events_default . 0)))
            `(:ok ((type . "m.room.create") (sender . "@a:s") (state_key . "")
                   (content . ,content)))))
      (neoment-room--fetch-power-levels "!r:s")
      (seq-count (lambda (id) (equal id "!r:s")) refreshed))))

(ert-deftest neoment-room-fetch-create-sets-predecessor ()
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (path)
          (if (string-suffix-p "m.room.power_levels/" path)
              '(:ok ((events_default . 0)))
            '(:ok ((type . "m.room.create") (sender . "@a:s") (state_key . "")
                   (content . ((room_version . "10")
                               (predecessor . ((room_id . "!old:s")))))))))
      (neoment-room--fetch-power-levels "!r:s")
      (should (equal (neoment-room-predecessor room)
                     '(:room-id "!old:s" :sender "@a:s"))))
    (should (string-prefix-p "This room continues an older room."
                             (neoment-room-test-plain "!r:s"))))
  ;; A changed predecessor re-renders the room buffers once more.
  (should (= (neoment-room-test-fetch-create-refreshes
              '((room_version . "10") (predecessor . ((room_id . "!old:s")))))
             (1+ (neoment-room-test-fetch-create-refreshes
                  '((room_version . "10")))))))

(ert-deftest neoment-moderation-fetch-power-levels-callback ()
  (neoment-room-test
    (let ((info-refreshed nil)
          (called 0))
      (cl-letf (((symbol-function 'neoment-room-info-refresh)
                 (lambda (room-id) (push room-id info-refreshed))))
        (neoment-room-test-with-api (lambda (_) '(:ok ((kick . 75))))
          (neoment-moderation-fetch-power-levels "!r:s" (lambda () (cl-incf called)))
          (should (equal (mapcar #'car requests) (list neoment-room-test-power-path)))
          (should (equal (plist-get (neoment-room-power-levels room) :kick) 75))
          (should (equal info-refreshed '("!r:s")))
          (should (= called 1))
          ;; Known now: nothing is fetched, nothing is called.
          (setq requests nil)
          (neoment-moderation-fetch-power-levels "!r:s" (lambda () (cl-incf called)))
          (should-not requests)
          (should (= called 1))))
      ;; A failed fetch calls nothing.
      (setf (neoment-room-power-levels room) nil)
      (setq info-refreshed nil)
      (cl-letf (((symbol-function 'neoment-room-info-refresh)
                 (lambda (room-id) (push room-id info-refreshed))))
        (neoment-room-test-with-api (lambda (_) '(:error (:status 500 :error "Oops")))
          (neoment-moderation-fetch-power-levels "!r:s" (lambda () (cl-incf called)))
          (should-not info-refreshed)
          (should (= called 1)))))))

(ert-deftest neoment-room-fetch-power-levels-404 ()
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found")))
      (neoment-room--fetch-power-levels "!r:s")
      (should (neoment-room-power-levels room))
      (should (equal (plist-get (neoment-room-power-levels room) :state-default) 0))
      (should (neoment-room-can-send-p room "m.room.message"))
      (should (member "!r:s" refreshed))
      (should-not neoment-test--messages))))

(ert-deftest neoment-room-fetch-power-levels-other-error ()
  (neoment-room-test
    (neoment-room-test-with-api
        (lambda (_) '(:error (:status 500 :error "Oops")))
      (neoment-room--fetch-power-levels "!r:s")
      (should-not (neoment-room-power-levels room))
      (should-not (neoment-room-creators room))
      (should-not refreshed)
      (should-not neoment-test--messages))))

(ert-deftest neoment-room-fetch-power-levels-skipped-when-known ()
  (neoment-room-test
    (setf (neoment-room-power-levels room)
          '(:users nil :users-default nil :events nil :events-default nil)
          (neoment-room-creators-known room) t)
    (neoment-room-test-with-api (lambda (_) '(:ok nil))
      (neoment-room--fetch-power-levels "!r:s")
      (should-not requests))))

;; Power levels from a sync, creators never learned (an older cache):
;; only the create event is fetched, and a creator loses the notice.
(ert-deftest neoment-room-fetch-creators-when-levels-known ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-read-only room)
    (should (string-search neoment-room-test-notice (neoment-room-test-plain "!r:s")))
    (neoment-room-test-with-api
        (lambda (_) '(:ok ((type . "m.room.create") (sender . "@me:s") (state_key . "")
                          (content . ((room_version . "12"))))))
      (neoment-room--fetch-power-levels "!r:s")
      (should (equal (mapcar #'car requests) (list neoment-room-test-create-path)))
      (should (neoment-room-creators-known room))
      (should (equal (neoment-room-creators room) '("@me:s")))
      (should (member "!r:s" refreshed))
      (should-not (string-search neoment-room-test-notice
                                 (neoment-room-test-plain "!r:s"))))))

(ert-deftest neoment-room-fetch-create-of-older-version-marks-known ()
  (neoment-room-test
    (neoment-room-test-read-only room)
    (neoment-room-test-with-api
        (lambda (_) '(:ok ((type . "m.room.create") (sender . "@a:s") (state_key . "")
                          (content . ((room_version . "10"))))))
      (neoment-room--fetch-power-levels "!r:s")
      (should (neoment-room-creators-known room))
      (should-not (neoment-room-creators room))
      (should-not refreshed)
      ;; Now both are known: nothing is fetched again.
      (setq requests nil)
      (neoment-room--fetch-power-levels "!r:s")
      (should-not requests))))

(ert-deftest neoment-room-fetch-create-error-leaves-creators-unknown ()
  (neoment-room-test
    (neoment-room-test-read-only room)
    (neoment-room-test-with-api (lambda (_) '(:error (:status 500 :error "Oops")))
      (neoment-room--fetch-power-levels "!r:s")
      (should-not (neoment-room-creators-known room))
      (should-not neoment-test--messages))))

(ert-deftest neoment-room-fetch-create-keeps-sync-value ()
  (neoment-room-test
    (neoment-room-test-read-only room)
    (let ((callbacks nil))
      (cl-letf (((symbol-function 'neoment-api-request)
                 (lambda (_method _path &rest args)
                   (push (plist-get args :callback) callbacks))))
        (neoment-room--fetch-power-levels "!r:s"))
      ;; A sync delivers the create event while the request is in flight.
      (neoment-events-handle room (neoment-test-event
                                   "m.room.create" :sender "@a:s" :state-key ""
                                   :content '((room_version . "12"))))
      (dolist (cb callbacks)
        (funcall cb '(:ok ((type . "m.room.create") (sender . "@me:s") (state_key . "")
                           (content . ((room_version . "12")))))))
      (should (equal (neoment-room-creators room) '("@a:s"))))))

(ert-deftest neoment-room-fetch-power-levels-keeps-sync-value ()
  (neoment-room-test
    (let ((sync-levels '(:users nil :users-default nil :events nil :events-default 0))
          (callbacks nil))
      (cl-letf (((symbol-function 'neoment-api-request)
                 (lambda (_method _path &rest args)
                   (push (plist-get args :callback) callbacks))))
        (neoment-room--fetch-power-levels "!r:s"))
      ;; A sync event lands while the requests are in flight.
      (setf (neoment-room-power-levels room) sync-levels)
      (dolist (cb callbacks) (funcall cb '(:ok ((events_default . 50)))))
      (should (equal (neoment-room-power-levels room) sync-levels)))))

(ert-deftest neoment-room-open-fetches-unknown-power-levels ()
  (neoment-room-test
    (let ((fetched nil))
      (cl-letf (((symbol-function 'neoment-room--fetch-power-levels)
                 (lambda (room-id) (push room-id fetched)))
                ((symbol-function 'neoment-room--fetch-members) #'ignore)
                ((symbol-function 'neoment-room-load-more) #'ignore)
                ((symbol-function 'neoment-room-mark-read) #'ignore))
        (save-window-excursion
          (let ((buffer (neoment-room-open "!r:s")))
            (unwind-protect (should (equal fetched '("!r:s")))
              (kill-buffer buffer))))))))

(ert-deftest neoment-room-open-existing-buffer-fetches-unknown-levels ()
  (neoment-room-test
    (cl-letf (((symbol-function 'neoment-room--fetch-members) #'ignore)
              ((symbol-function 'neoment-room-load-more) #'ignore)
              ((symbol-function 'neoment-room-mark-read) #'ignore)
              ((symbol-function 'neoment-rooms-schedule-refresh) #'ignore))
      (save-window-excursion
        (let ((buffer (neoment-room-test-with-api (lambda (_) '(:error (:status 500)))
                        (neoment-room-open "!r:s"))))
          (unwind-protect
              (progn
                ;; The buffer exists: opening again takes the other
                ;; branch, which still fetches what is unknown.
                (neoment-room-test-with-api
                    (lambda (path)
                      (if (string-suffix-p "m.room.power_levels/" path)
                          '(:ok ((events_default . 50) (users . ((@me:s . 0)))))
                        '(:ok ((type . "m.room.create") (sender . "@a:s")
                               (state_key . "") (content . ((room_version . "10")))))))
                  (should (eq (neoment-room-open "!r:s") buffer))
                  (should (member (cons neoment-room-test-power-path nil) requests))
                  (should (member (cons neoment-room-test-create-path
                                        '((format . "event")))
                                  requests))
                  (should (equal (plist-get (neoment-room-power-levels room)
                                            :events-default)
                                 50))
                  (should (neoment-room-creators-known room))
                  (should (member "!r:s" refreshed))
                  ;; Both known now: opening again sends nothing.
                  (setq requests nil)
                  (neoment-room-open "!r:s")
                  (should-not requests)))
            (kill-buffer buffer)))))))

(ert-deftest neoment-room-render-thread-read-only-notice ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0)
                           :thread-replies-count 1)
    (neoment-room-test-msg room "$t1" "@bob:s" "reply" (neoment-room-test-ts 9 1 0)
                           :thread-root-id "$root")
    (should-not (string-search neoment-room-test-notice
                               (neoment-room-test-plain "!r:s" "$root")))
    (neoment-room-test-read-only room)
    (let ((lines (neoment-room-test-displayed "!r:s" "$root")))
      (should (equal (last lines 2) (list "" neoment-room-test-notice))))
    (should (string-search "reply" (neoment-room-test-plain "!r:s" "$root")))))

;;;; Read receipts

(defun neoment-room-test-receipt (room user event-id ts &optional thread event-ts)
  "Keep USER's receipt on EVENT-ID at TS in THREAD (default main) of ROOM."
  (let* ((all (neoment-room-receipts room))
         (key (or thread "main"))
         (users (or (gethash key all) (puthash key (make-hash-table :test 'equal) all))))
    (puthash user (append (list :event-id event-id :ts ts)
                          (and event-ts (list :event-ts event-ts)))
             users)))

(defun neoment-room-test-receipt-lines (room-id &optional thread)
  "Return the `Read by' lines of ROOM-ID (THREAD), trimmed, in order."
  (delq nil (mapcar (lambda (line)
                      (let ((line (string-trim line)))
                        (and (string-prefix-p "Read by " line) line)))
                    (neoment-room-test-displayed room-id thread))))

(defun neoment-room-test-reader-of (room-id user &optional thread)
  "Return the body of the message USER is named under in ROOM-ID (THREAD)."
  (let ((room (neoment-get-room room-id)))
    (let* ((messages (neoment-room--visible-messages room thread))
           (placement (neoment-room--receipt-placement
                       room messages (neoment-room--receipt-thread thread)))
           (found nil))
      (maphash (lambda (m readers)
                 (when (assoc user readers)
                   (setq found (neoment-message-content m))))
               placement)
      found)))

(ert-deftest neoment-room-receipt-on-reaction ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" 1000)
    (neoment-room-test-msg room "$bye" "@alice:s" "bye" 3000)
    (puthash "$react" (neoment-test-event "m.reaction" :id "$react" :ts 2000 :sender "@bob:s")
             (neoment-room-events room))
    (neoment-room-test-receipt room "@bob:s" "$react" 5000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "hi"))
    (should (equal (neoment-room-test-receipt-lines "!r:s") '("Read by Bob")))))

(ert-deftest neoment-room-receipt-on-event-loaded-later ()
  (neoment-room-test
    (neoment-room-test-msg room "$new" "@alice:s" "new" 5000)
    (neoment-room-test-receipt room "@bob:s" "$old" 6000)
    ;; Not loaded: not shown.
    (should-not (neoment-room-test-reader-of "!r:s" "@bob:s"))
    (should-not (neoment-room-test-receipt-lines "!r:s"))
    ;; Older history holding $old is loaded.
    (neoment-room-test-msg room "$older" "@alice:s" "older" 1000)
    (neoment-room-test-msg room "$old" "@alice:s" "old" 2000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "old"))
    ;; A receipt on a hidden event placed by its timestamp.
    (puthash "$state" (neoment-test-event "m.room.topic" :id "$state" :ts 1500)
             (neoment-room-events room))
    (neoment-room-test-receipt room "@carol:s" "$state" 6000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@carol:s") "older"))
    ;; The recorded event timestamp places an unloaded event.
    (neoment-room-test-receipt room "@dave:s" "$gone" 6000 nil 2500)
    (should (equal (neoment-room-test-reader-of "!r:s" "@dave:s") "old"))
    ;; Older than every shown message: not shown.
    (neoment-room-test-receipt room "@dave:s" "$gone" 6000 nil 10)
    (should-not (neoment-room-test-reader-of "!r:s" "@dave:s"))))

(ert-deftest neoment-room-receipt-on-edited-message ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" 1000 :edit-data '(:id "$hi" :timestamp 2))
    (neoment-room-test-receipt room "@bob:s" "$hi" 5000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "hi"))))

;; hi (1000), bye (2000), then an edit of hi sent at 3000.
(defun neoment-room-test-edited-hi (room)
  "Add hi, bye and an edit $edit of hi sent at 3000 to ROOM."
  (let ((hi (neoment-room-test-msg room "$edit" "@alice:s" "hi!" 1000
                                   :edit-data '(:id "$hi" :timestamp 3000))))
    (remhash "$edit" (neoment-room-messages room))
    (puthash "$hi" hi (neoment-room-messages room)))
  (neoment-room-test-msg room "$bye" "@alice:s" "bye" 2000))

(ert-deftest neoment-room-receipt-on-edit-event ()
  (neoment-room-test
    (neoment-room-test-edited-hi room)
    ;; Placed by the edit's own timestamp, not on the edited message.
    (neoment-room-test-receipt room "@bob:s" "$edit" 5000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "bye"))
    ;; The same through the raw events table.
    (puthash "$edit" (neoment-test-event "m.room.message" :id "$edit" :ts 3000)
             (neoment-room-events room))
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "bye"))
    ;; A receipt on the original id still lands on it.
    (neoment-room-test-receipt room "@carol:s" "$hi" 5000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@carol:s") "hi!"))))

(ert-deftest neoment-room-event-timestamp-of-edit ()
  (neoment-room-test
    (neoment-room-test-edited-hi room)
    ;; No raw events (a cached or untracked room): the edit's timestamp.
    (should (= (neoment-room-event-timestamp room "$edit") 3000))
    (should (= (neoment-room-event-timestamp room "$hi") 1000))
    ;; Recorded with a receipt on the edit.
    (neoment-events-handle room (neoment-test-event
                                 "m.receipt" :content '(($edit . ((m.read . ((@bob:s . ((ts . 5000))))))))))
    (should (= (plist-get (gethash "@bob:s" (neoment-room-thread-receipts room "main"))
                          :event-ts)
               3000))
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "bye"))))

(ert-deftest neoment-room-receipt-placement-lookup-once ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" 1000)
    (neoment-room-test-msg room "$bye" "@alice:s" "bye" 3000)
    (puthash "$react" (neoment-test-event "m.reaction" :id "$react" :ts 2000)
             (neoment-room-events room))
    (dotimes (i 20)
      (neoment-room-test-receipt room (format "@u%d:s" i) "$react" 5000))
    (neoment-room-test-receipt room "@old:s" "$gone" 5000 nil 10)
    (neoment-room-test-receipt room "@rec:s" "$gone2" 5000 nil 2500)
    (let ((builds 0)
          (single 0))
      (advice-add 'neoment-room--event-timestamps :before
                  (lambda (&rest _) (setq builds (1+ builds)))
                  '((name . neoment-room-test-count)))
      (advice-add 'neoment-room-event-timestamp :before
                  (lambda (&rest _) (setq single (1+ single)))
                  '((name . neoment-room-test-count)))
      (unwind-protect
          (let ((placement (neoment-room--receipt-placement
                            room (neoment-room--visible-messages room nil) "main")))
            (should (= builds 1))
            (should (= single 0))
            ;; The 20 on the reaction and @rec:s, but not @old:s.
            (should (= (length (gethash (neoment-room-get-message room "$hi") placement))
                       21))
            (should-not (gethash (neoment-room-get-message room "$bye") placement)))
        (advice-remove 'neoment-room--event-timestamps 'neoment-room-test-count)
        (advice-remove 'neoment-room-event-timestamp 'neoment-room-test-count)))
    ;; The recorded timestamps need no lookup.
    (should (equal (neoment-room-test-reader-of "!r:s" "@rec:s") "hi"))
    (should-not (neoment-room-test-reader-of "!r:s" "@old:s"))))

(ert-deftest neoment-room-thread-receipt-not-in-room-buffer ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@alice:s" "root" 1000 :thread-replies-count 1)
    (neoment-room-test-msg room "$r1" "@carol:s" "reply" 2000 :thread-root-id "$root")
    (neoment-room-test-receipt room "@bob:s" "$r1" 3000 "$root")
    (should-not (neoment-room-test-receipt-lines "!r:s"))
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s" "$root") "reply"))
    (should (equal (neoment-room-test-receipt-lines "!r:s" "$root") '("Read by Bob")))
    ;; A main receipt on a thread reply falls back to the earlier main message.
    (neoment-room-test-receipt room "@dave:s" "$r1" 3000)
    (should (equal (neoment-room-test-reader-of "!r:s" "@dave:s") "root"))
    (should (equal (neoment-room-test-receipt-lines "!r:s") '("Read by Dave")))
    (should (equal (neoment-room-test-receipt-lines "!r:s" "$root") '("Read by Bob")))))

(ert-deftest neoment-room-receipt-line-two-readers ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" (neoment-room-test-ts 9 0 0)
                           :reactions '(("👍" ("$r1" . "@bob:s"))))
    (neoment-room-test-receipt room "@bob:s" "$hi" 2000)
    (neoment-room-test-receipt room "@carol:s" "$hi" 1000)
    (let ((lines (neoment-room-test-displayed "!r:s")))
      ;; After the reactions, newest receipt first.
      (should (equal (string-trim (car (last lines))) "Read by Bob, Carol"))
      (should (equal (car (last lines 2)) (neoment-room-test-bubble "👍"))))
    (let* ((text (neoment-room-render "!r:s"))
           (pos (string-search "Read by" text)))
      (should (memq 'neoment-comment (ensure-list (get-text-property pos 'face text))))
      (should (get-text-property pos 'neoment-decoration text))
      (should (equal (get-text-property pos 'neoment-message text) "$hi"))
      (should-not (get-text-property pos 'neoment-header text))
      ;; Right-aligned.
      (should (eq (car-safe (get-text-property (1- pos) 'display text)) 'space)))))

(ert-deftest neoment-room-receipt-line-truncated ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@me:s" "hi" 1000)
    (dolist (u '("@alice:s" "@bob:s" "@carol:s" "@dave:s" "@eve:s"))
      (neoment-room-test-receipt room u "$hi" (* 100 (length u))))
    (neoment-room-test-receipt room "@alice:s" "$hi" 5000)
    (neoment-room-test-receipt room "@bob:s" "$hi" 4000)
    (neoment-room-test-receipt room "@carol:s" "$hi" 3000)
    (neoment-room-test-receipt room "@dave:s" "$hi" 2000)
    (neoment-room-test-receipt room "@eve:s" "$hi" 1000)
    (should (equal (neoment-room-test-receipt-lines "!r:s")
                   '("Read by Alice, Bob, Carol +2")))))

(ert-deftest neoment-room-receipt-line-own-left-out ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" 1000)
    (neoment-room-test-receipt room "@me:s" "$hi" 2000)
    (should-not (neoment-room-test-receipt-lines "!r:s"))))

(ert-deftest neoment-room-receipt-line-reader-moves-on ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" 1000)
    (neoment-room-test-msg room "$bye" "@alice:s" "bye" 2000)
    (neoment-events-handle room (neoment-test-event
                                 "m.receipt" :content '(($hi . ((m.read . ((@bob:s . ((ts . 3000))))))))))
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "hi"))
    (neoment-events-handle room (neoment-test-event
                                 "m.receipt" :content '(($bye . ((m.read . ((@bob:s . ((ts . 4000))))))))))
    (should (equal (neoment-room-test-reader-of "!r:s" "@bob:s") "bye"))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (equal (string-trim (car (last lines))) "Read by Bob"))
      (should (= (length (neoment-room-test-receipt-lines "!r:s")) 1)))))

(ert-deftest neoment-room-receipt-line-turned-off ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" 1000)
    (neoment-events-handle room (neoment-test-event
                                 "m.receipt" :content '(($hi . ((m.read . ((@bob:s . ((ts . 3000))))))))))
    (let ((neoment-show-read-receipts nil))
      (should-not (neoment-room-test-receipt-lines "!r:s")))
    (should (neoment-room-thread-receipts room "main"))
    (should (neoment-room-test-receipt-lines "!r:s"))))

(ert-deftest neoment-room-receipt-line-not-copied ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-receipt room "@bob:s" "$hi" 2000)
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (should (string-search "Read by Bob" (buffer-string)))
        ;; Only the body and its line end are copied.
        (should (equal (filter-buffer-substring (point-min) (point-max)) "hi\n")))
      (kill-buffer buffer))))

;;;; Receipt type and threaded receipts

(ert-deftest neoment-room-mark-read-receipt-type ()
  (neoment-room-test
    (neoment-room-test-msg room "$1" "@alice:s" "a" 1000)
    (setf (neoment-room-last-activity room) '(:timestamp 1000 :event-id "$1" :age 0)
          (neoment-room-unread-activity room) '(:timestamp 1000 :event-id "$1" :age 0))
    (let ((neoment-read-receipt-type 'private))
      (neoment-room-mark-read "!r:s"))
    (should (equal (mapcar (lambda (r) (plist-get r :json))
                           (neoment-room-test-read-markers-requests))
                   '(((m.fully_read . "$1") (m.read.private . "$1")))))
    (should-not (neoment-room-unread-p room))
    ;; Public by default.
    (setf (neoment-room-read-receipt room) nil
          (neoment-room-fully-read room) nil)
    (setq neoment-test--requests nil)
    (neoment-room-mark-read "!r:s")
    (should (equal (mapcar (lambda (r) (plist-get r :json))
                           (neoment-room-test-read-markers-requests))
                   '(((m.fully_read . "$1") (m.read . "$1")))))))

(ert-deftest neoment-room-set-read-marker-receipt-type ()
  (neoment-room-test
    (neoment-room-test-msg room "$hi" "@alice:s" "hi" (neoment-room-test-ts 9 0 0))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "hi")
        (setq neoment-test--requests nil)
        (let ((neoment-read-receipt-type 'private))
          (neoment-room-set-read-marker))
        (should (equal (mapcar (lambda (r) (plist-get r :json))
                               (neoment-room-test-read-markers-requests))
                       '(((m.fully_read . "$hi") (m.read.private . "$hi")))))
        (setq neoment-test--requests nil)
        (neoment-room-set-read-marker)
        (should (equal (mapcar (lambda (r) (plist-get r :json))
                               (neoment-room-test-read-markers-requests))
                       '(((m.fully_read . "$hi") (m.read . "$hi"))))))
      (kill-buffer buffer))))

(ert-deftest neoment-room-api-send-receipt ()
  (neoment-room-test
    (neoment-room-test-msg room "$r1" "@bob:s" "reply" 2000 :thread-root-id "$root")
    (setf (neoment-room-read-receipt room) '(:event-id "$a" :ts 1)
          (neoment-room-fully-read room) "$a")
    (neoment-api-send-receipt "!r:s" "m.read.private" "$r1" "$root")
    (let ((req (car neoment-test--requests)))
      (should (eq (plist-get req :method) 'post))
      (should (equal (plist-get req :url)
                     "https://hs.example/_matrix/client/v3/rooms/%21r%3As/receipt/m.read.private/%24r1"))
      (should (equal (plist-get req :json) '((thread_id . "$root")))))
    ;; Stored first, without touching the room's read state.
    (let ((own (gethash "@me:s" (neoment-room-thread-receipts room "$root"))))
      (should (equal (plist-get own :event-id) "$r1"))
      (should (equal (plist-get own :event-ts) 2000)))
    (should (equal (neoment-room-read-receipt room) '(:event-id "$a" :ts 1)))
    (should (equal (neoment-room-fully-read room) "$a"))))

(defun neoment-room-test-receipt-requests ()
  "Return the /receipt/ requests sent so far."
  (seq-filter (lambda (r) (string-search "/receipt/" (plist-get r :url)))
              neoment-test--requests))

(defmacro neoment-room-test-thread (&rest body)
  "Run BODY in the selected `$root' thread buffer `buffer' of !r:s."
  (declare (indent 0))
  `(save-window-excursion
     (let ((buffer (generate-new-buffer "neoment-thread-test")))
       (unwind-protect
           (progn
             (switch-to-buffer buffer)
             (neoment-room--setup-buffer buffer "!r:s" "$root")
             (with-current-buffer buffer ,@body))
         (kill-buffer buffer)))))

(defun neoment-room-test-thread-messages (room)
  "Add the root $root and the replies $r1, $r2 to ROOM."
  (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0)
                         :thread-replies-count 2)
  (neoment-room-test-msg room "$r1" "@bob:s" "first reply" (neoment-room-test-ts 9 1 0)
                         :thread-root-id "$root")
  (neoment-room-test-msg room "$r2" "@bob:s" "second reply" (neoment-room-test-ts 9 2 0)
                         :thread-root-id "$root"))

(ert-deftest neoment-room-read-a-thread ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-receipt room "@me:s" "$r1" 10 "$root")
    (setf (neoment-room-read-receipt room) '(:event-id "$x" :ts 1)
          (neoment-room-fully-read room) "$x"
          (neoment-room-unread room) t)
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (let ((reqs (neoment-room-test-receipt-requests)))
        (should (= (length reqs) 1))
        (should (equal (plist-get (car reqs) :url)
                       "https://hs.example/_matrix/client/v3/rooms/%21r%3As/receipt/m.read/%24r2"))
        (should (equal (plist-get (car reqs) :json) '((thread_id . "$root")))))
      (should-not (neoment-room-test-read-markers-requests))
      (should (equal (neoment-room-read-receipt room) '(:event-id "$x" :ts 1)))
      (should (equal (neoment-room-fully-read room) "$x"))
      (should (eq (neoment-room-unread room) t))
      ;; Already read: a re-render or a window change sends nothing more.
      (neoment-room-render-buffer)
      (neoment-room--on-window-change)
      (should (= (length (neoment-room-test-receipt-requests)) 1))
      ;; The private type.
      (neoment-room-test-msg room "$r3" "@bob:s" "third" (+ (neoment--now-ms) 1000)
                             :thread-root-id "$root")
      (let ((neoment-read-receipt-type 'private))
        (neoment-room--on-window-change))
      (should (string-suffix-p "/receipt/m.read.private/%24r3"
                               (plist-get (car (last (neoment-room-test-receipt-requests)))
                                          :url))))))

(ert-deftest neoment-room-thread-receipt-error ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-test-with-http (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN")))
      (neoment-room-test-thread
        (neoment-room-render-buffer)
        (should (neoment-test-message-p
                 "Failed to mark the thread in 'dev' as read: M_FORBIDDEN"))
        ;; Not retried until a newer reply arrives.
        (neoment-room-render-buffer)
        (should (= (length (neoment-room-test-receipt-requests)) 1))))))

(ert-deftest neoment-room-thread-without-replies ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (neoment-room--on-window-change)
      (should-not (neoment-room-test-receipt-requests)))))

(ert-deftest neoment-room-read-marker-in-thread-buffer ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (setf (neoment-room-read-receipt room) '(:event-id "$x" :ts 1)
          (neoment-room-fully-read room) "$x"
          (neoment-room-unread room) t)
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (setq neoment-test--requests nil)
      (goto-char (point-min))
      (search-forward "first reply")
      (neoment-room-set-read-marker)
      (should (equal (mapcar (lambda (r) (list (plist-get r :url) (plist-get r :json)))
                             neoment-test--requests)
                     '(("https://hs.example/_matrix/client/v3/rooms/%21r%3As/receipt/m.read/%24r1"
                        ((thread_id . "$root"))))))
      (should (equal (plist-get (gethash "@me:s" (neoment-room-thread-receipts room "$root"))
                                :event-id)
                     "$r1"))
      (should (equal (neoment-room-read-receipt room) '(:event-id "$x" :ts 1)))
      (should (equal (neoment-room-fully-read room) "$x"))
      (should (eq (neoment-room-unread room) t)))))

(ert-deftest neoment-room-read-marker-in-thread-survives-rerender ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-thread
      ;; Opening the thread marks $r2.
      (neoment-room-render-buffer)
      (should (string-suffix-p "/%24r2" (plist-get (car (neoment-room-test-receipt-requests))
                                                   :url)))
      (setq neoment-test--requests nil)
      (goto-char (point-min))
      (search-forward "first reply")
      (neoment-room-set-read-marker)
      (should (= (length (neoment-room-test-receipt-requests)) 1))
      (setq neoment-test--requests nil)
      ;; The server echo of the receipt, then a member receipt.
      (neoment-events-handle
       room (neoment-test-event
             "m.receipt" :content `(($r1 . ((m.read . ((@me:s . ((ts . ,(neoment--now-ms))
                                                               (thread_id . "$root"))))))))))
      (neoment-room-render-buffer)
      (neoment-room--on-window-change)
      (neoment-events-handle
       room (neoment-test-event
             "m.receipt" :content `(($r2 . ((m.read . ((@bob:s . ((ts . ,(neoment--now-ms))
                                                                (thread_id . "$root"))))))))))
      (neoment-room-render-buffer)
      (should-not (neoment-room-test-receipt-requests))
      (should (equal (plist-get (gethash "@me:s" (neoment-room-thread-receipts room "$root"))
                                :event-id)
                     "$r1"))
      ;; A reply sent after the receipt is marked.
      (neoment-room-test-msg room "$r3" "@bob:s" "third" (+ (neoment--now-ms) 1000)
                             :thread-root-id "$root")
      (neoment-room-render-buffer)
      (let ((reqs (neoment-room-test-receipt-requests)))
        (should (= (length reqs) 1))
        (should (string-suffix-p "/receipt/m.read/%24r3" (plist-get (car reqs) :url)))))))

;;;; Read marker holds (issue #211)

(defmacro neoment-room-test-selected (&rest body)
  "Run BODY in the selected room buffer `buffer' of !r:s."
  (declare (indent 0))
  `(save-window-excursion
     (let ((buffer (generate-new-buffer "neoment-room-test")))
       (unwind-protect
           (progn
             (switch-to-buffer buffer)
             (neoment-room--setup-buffer buffer "!r:s")
             (with-current-buffer buffer ,@body))
         (kill-buffer buffer)))))

(defun neoment-room-test-handle-msg (room id body ts &optional sender)
  "Handle the message ID with BODY at TS from SENDER (default @bob:s) in ROOM."
  (neoment-events-handle
   room (neoment-test-event "m.room.message" :id id :sender (or sender "@bob:s") :ts ts
                            :content `((msgtype . "m.text") (body . ,body)))))

(defun neoment-room-test-handle-receipt (room user event-id ts &optional thread)
  "Handle USER's m.read receipt on EVENT-ID at TS in THREAD of ROOM."
  (let* ((data `((ts . ,ts) ,@(and thread `((thread_id . ,thread)))))
         (users (list (cons (intern user) data)))
         (content (list (cons (intern event-id) (list (cons 'm.read users))))))
    (neoment-events-handle room (neoment-test-event "m.receipt" :content content))))

(ert-deftest neoment-room-stable-rerender-edit-window ()
  ;; Issue #231: window start and point stay on an edited message.
  (neoment-room-test
    (neoment-room-test-handle-msg room "$a" "first message" 1000)
    (neoment-room-test-handle-msg room "$b" "second" 2000)
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (let ((w (selected-window)))
        (goto-char (point-min))
        (search-forward "first m")
        (set-window-point w (point))
        (set-window-start w (save-excursion (beginning-of-line) (point)) t)
        (should (equal (get-text-property (window-start w) 'neoment-message) "$a"))
        (neoment-events-handle
         room (neoment-room-test-edit-event
               "$e" (copy-sequence "$a") "m.text" "first message edited" 3000 "@bob:s"))
        (neoment-room-render-buffer)
        (should-not (= (window-point w) (point-max)))
        (should (equal (get-text-property (window-point w) 'neoment-message) "$a"))
        (should (equal (get-text-property (window-start w) 'neoment-message) "$a"))))))

(defun neoment-room-test-marker-after-p (before after)
  "Return non-nil when the \"New messages\" line is between BEFORE and AFTER."
  (let* ((text (buffer-substring-no-properties (point-min) (point-max)))
         (marker (string-search "New messages" text)))
    (and marker
         (< (string-search before text) marker (string-search after text)))))

(ert-deftest neoment-room-read-held-p ()
  (neoment-room-test
    (should-not (neoment-room--read-held-p room "main" 1000 "$1"))
    (neoment-room--set-read-hold room "main" 2000 "$2")
    (should (neoment-room--read-held-p room "main" 1000 "$1"))
    (should (neoment-room--read-held-p room "main" 2000 "$2"))
    ;; Not a number: not held, hold kept.
    (should-not (neoment-room--read-held-p room "main" nil "$2"))
    (should (equal (gethash "main" (neoment-room-read-holds room)) '(2000 . "$2")))
    ;; Threads are held separately.
    (should-not (neoment-room--read-held-p room "$root" 1000 "$r1"))
    ;; A later timestamp ends the hold.
    (should-not (neoment-room--read-held-p room "main" 2001 "$3"))
    (should-not (gethash "main" (neoment-room-read-holds room)))
    ;; So does another message with the same timestamp, in a thread too.
    (neoment-room--set-read-hold room "$root" 2000 "$r2")
    (should (neoment-room--read-held-p room "$root" 2000 "$r2"))
    (should-not (neoment-room--read-held-p room "$root" 2000 "$r3"))
    (should-not (gethash "$root" (neoment-room-read-holds room)))
    ;; A timestamp that is not a number removes the hold.
    (neoment-room--set-read-hold room "main" 2000 "$2")
    (neoment-room--set-read-hold room "main" nil nil)
    (should-not (gethash "main" (neoment-room-read-holds room)))))

(ert-deftest neoment-room-read-marker-hold-same-timestamp ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$2" :sender "@bob:s"
                              :ts (neoment-room-test-ts 9 1 0) :unsigned '((age . 5000))
                              :content '((msgtype . "m.text") (body . "second msg"))))
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "first msg")
      (neoment-room-set-read-marker)
      (should (equal (gethash "main" (neoment-room-read-holds room))
                     (cons (neoment-room-test-ts 9 1 0) "$2")))
      (setq neoment-test--requests nil)
      (neoment-room-render-buffer)
      (should-not (neoment-room-test-read-markers-requests))
      ;; A newer message sent in the same millisecond as $2.
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$3" :sender "@bob:s"
                                :ts (neoment-room-test-ts 9 1 0) :unsigned '((age . 1000))
                                :content '((msgtype . "m.text") (body . "third msg"))))
      (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$3"))
      (neoment-room-render-buffer)
      (should (equal (mapcar (lambda (r) (plist-get r :json))
                             (neoment-room-test-read-markers-requests))
                     '(((m.fully_read . "$3") (m.read . "$3")))))
      (should-not (gethash "main" (neoment-room-read-holds room))))))

(ert-deftest neoment-room-read-marker-hold-ignores-thread-replies ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$2" "second msg" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "first msg")
      (neoment-room-set-read-marker)
      (setq neoment-test--requests nil)
      ;; A newer thread reply from another member, outside a limited timeline.
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$r1" :sender "@bob:s"
                                :ts (neoment-room-test-ts 9 2 0)
                                :content '((msgtype . "m.text") (body . "a reply")
                                           (m.relates_to . ((rel_type . "m.thread")
                                                            (event_id . "$1"))))))
      (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$r1"))
      (neoment-room-render-buffer)
      (should-not (neoment-room-test-read-markers-requests))
      (should (equal (gethash "main" (neoment-room-read-holds room))
                     (cons (neoment-room-test-ts 9 1 0) "$2"))))))

(ert-deftest neoment-room-read-marker-error-removes-hold ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$2" "second msg" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "first msg")
      (neoment-test-with-http (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN")))
        (neoment-room-set-read-marker))
      (should (neoment-test-message-p "Failed to set the read marker: M_FORBIDDEN"))
      (should-not (gethash "main" (neoment-room-read-holds room))))))

(ert-deftest neoment-room-read-marker-in-thread-error-removes-hold ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "first reply")
      (neoment-test-with-http (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN")))
        (neoment-room-set-read-marker))
      (should (neoment-test-message-p "Failed to set the read marker: M_FORBIDDEN"))
      (should-not (gethash "$root" (neoment-room-read-holds room))))))

(ert-deftest neoment-room-read-marker-survives-rerender ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$2" "second msg" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-selected
      ;; Without a hold, the unread room is marked read.
      (neoment-room-render-buffer)
      (should (equal (mapcar (lambda (r) (plist-get r :json))
                             (neoment-room-test-read-markers-requests))
                     '(((m.fully_read . "$2") (m.read . "$2")))))
      (setq neoment-test--requests nil)
      (goto-char (point-min))
      (search-forward "first msg")
      (neoment-room-set-read-marker)
      (should (equal (mapcar (lambda (r) (plist-get r :json))
                             (neoment-room-test-read-markers-requests))
                     '(((m.fully_read . "$1") (m.read . "$1")))))
      (should (equal (gethash "main" (neoment-room-read-holds room))
                     (cons (neoment-room-test-ts 9 1 0) "$2")))
      (setq neoment-test--requests nil)
      ;; The server echo of the receipt, then another member's receipt.
      (neoment-room-test-handle-receipt room "@me:s" "$1" (neoment--now-ms))
      (neoment-room-render-buffer)
      (neoment-room-test-handle-receipt room "@bob:s" "$2" (neoment--now-ms))
      (neoment-room-render-buffer)
      (should-not (neoment-room-test-read-markers-requests))
      (should (neoment-room-test-marker-after-p "first msg" "second msg"))
      ;; Re-entering the buffer with no newer message.
      (neoment-room--on-window-change)
      (should-not (neoment-room-test-read-markers-requests))
      ;; A newer message from another member ends the hold.
      (neoment-room-test-handle-msg room "$3" "third msg" (neoment-room-test-ts 9 2 0))
      (neoment-room-render-buffer)
      (should (equal (mapcar (lambda (r) (plist-get r :json))
                             (neoment-room-test-read-markers-requests))
                     '(((m.fully_read . "$3") (m.read . "$3")))))
      (should-not (gethash "main" (neoment-room-read-holds room))))))

(ert-deftest neoment-room-read-marker-hold-ignores-own-messages ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$2" "second msg" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "first msg")
      (neoment-room-set-read-marker)
      (setq neoment-test--requests nil)
      ;; The user's own message does not make the room unread.
      (neoment-room-test-handle-msg room "$mine" "mine" (neoment-room-test-ts 9 2 0) "@me:s")
      (neoment-room-render-buffer)
      (should-not (neoment-room-test-read-markers-requests))
      (should (gethash "main" (neoment-room-read-holds room))))))

(ert-deftest neoment-room-read-marker-hold-clears-marked-unread ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$2" "second msg" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "first msg")
      (neoment-room-set-read-marker)
      (setq neoment-test--requests nil)
      (setf (neoment-room-unread room) t)
      (neoment-room--on-window-change)
      (should-not (neoment-room-unread room))
      (should (seq-find (lambda (r) (string-suffix-p "/account_data/m.marked_unread"
                                                     (plist-get r :url)))
                        neoment-test--requests))
      (should-not (neoment-room-test-read-markers-requests)))))

(ert-deftest neoment-room-read-message-racing-automatic-receipt ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$1" "first msg" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$2" "second msg" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (should (= (length (neoment-room-test-read-markers-requests)) 1))
      ;; The echo of the automatic receipt, stamped after $3 was sent.
      (neoment-room-test-handle-receipt room "@me:s" "$2" (neoment-room-test-ts 9 3 0))
      (should (> (plist-get (neoment-room-read-receipt room) :ts)
                 (neoment-room-test-ts 9 2 0)))
      (setq neoment-test--requests nil)
      (neoment-room-test-handle-msg room "$3" "third msg" (neoment-room-test-ts 9 2 0))
      (neoment-room-render-buffer)
      (should (equal (mapcar (lambda (r) (plist-get r :json))
                             (neoment-room-test-read-markers-requests))
                     '(((m.fully_read . "$3") (m.read . "$3"))))))))

(ert-deftest neoment-room-read-reply-racing-automatic-thread-receipt ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (should (string-suffix-p "/%24r2" (plist-get (car (neoment-room-test-receipt-requests))
                                                   :url)))
      ;; The receipt was stamped after $r3 was sent.
      (let ((own-ts (plist-get (gethash "@me:s" (neoment-room-thread-receipts room "$root"))
                               :ts)))
        (should (> own-ts (neoment-room-test-ts 9 3 0))))
      (setq neoment-test--requests nil)
      (neoment-room-test-msg room "$r3" "@bob:s" "third reply" (neoment-room-test-ts 9 3 0)
                             :thread-root-id "$root")
      (neoment-room-render-buffer)
      (let ((reqs (neoment-room-test-receipt-requests)))
        (should (= (length reqs) 1))
        (should (string-suffix-p "/receipt/m.read/%24r3" (plist-get (car reqs) :url)))))))

(ert-deftest neoment-room-read-thread-root-not-loaded ()
  (neoment-room-test
    (neoment-room-test-msg room "$r1" "@bob:s" "only reply" (neoment-room-test-ts 9 1 0)
                           :thread-root-id "$root")
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (let ((reqs (neoment-room-test-receipt-requests)))
        (should (= (length reqs) 1))
        (should (string-suffix-p "/receipt/m.read/%24r1" (plist-get (car reqs) :url)))))))

(ert-deftest neoment-room-read-marker-on-thread-root ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (setq neoment-test--requests nil)
      (goto-char (point-min))
      (search-forward "root")
      (neoment-room-set-read-marker)
      (should-not neoment-test--requests)
      (should (neoment-test-message-p "The thread root belongs to the room timeline")))))

;;;; Emotes and notices (issue #192)

(defun neoment-room-test-face-at (text s)
  "Return the faces of TEXT at the start of the first S, as a list."
  (ensure-list (get-text-property (string-search s text) 'face text)))

(defun neoment-room-test-emote (room id sender body ts &rest props)
  "Add an `m.emote' ID from SENDER with BODY at TS to ROOM, with PROPS."
  (apply #'neoment-room-test-msg room id sender body ts :msgtype "m.emote" props))

(defun neoment-room-test-notice-msg (room id sender body ts &rest props)
  "Add an `m.notice' ID from SENDER with BODY at TS to ROOM, with PROPS."
  (apply #'neoment-room-test-msg room id sender body ts :msgtype "m.notice" props))

(defun neoment-room-test-edit-event (id target msgtype body ts sender)
  "Return an edit event ID by SENDER of TARGET to MSGTYPE and BODY at TS."
  (neoment-test-event "m.room.message" :id id :ts ts :sender sender
                      :content `((msgtype . ,msgtype) (body . ,(concat "* " body))
                                 (m.new_content . ((msgtype . ,msgtype) (body . ,body)))
                                 (m.relates_to . ((rel_type . "m.replace")
                                                  (event_id . ,target))))))

(ert-deftest neoment-room-emote-sender-prefix ()
  (neoment-room-test
    (neoment-room-test-emote room "$a" "@alice:s" "waves" (neoment-room-test-ts 9 12 44))
    (should (equal (cdr (neoment-room-test-displayed "!r:s"))
                   '("09:12:44               Alice * Alice waves")))
    (let* ((text (neoment-room-render "!r:s"))
           (anchor (1- (string-search "* Alice" text)))
           (margin (neoment-test-margin (substring text anchor)))
           (margin-face (get-text-property (string-search "Alice" margin) 'face margin)))
      (should margin-face)
      (should (equal (get-text-property (string-search "Alice" text) 'face text) margin-face))
      (should (get-text-property (string-search "* Alice" text) 'neoment-decoration text))
      (should-not (get-text-property (string-search "waves" text) 'neoment-decoration text)))))

(ert-deftest neoment-room-emote-multi-line ()
  (neoment-room-test
    (neoment-room-test-emote room "$a" "@alice:s" "waves\nagain" (neoment-room-test-ts 9 12 44))
    (should (equal (cdr (neoment-room-test-displayed "!r:s"))
                   '("09:12:44               Alice * Alice waves" "again")))))

(ert-deftest neoment-room-emote-formatted ()
  (neoment-room-test
    (neoment-room-test-emote room "$a" "@alice:s" "waves" (neoment-room-test-ts 9 12 44)
                             :formatted-content "<strong>waves</strong>")
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "waves")
        (should (equal (neoment-room-test-visible-line)
                       "09:12:44               Alice * Alice waves"))
        (should (memq 'neoment-bold
                      (ensure-list (get-text-property (match-beginning 0) 'face)))))
      (kill-buffer buffer))))

(ert-deftest neoment-room-emote-reply ()
  (neoment-room-test
    (let ((alice (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0)
                                        :msgtype "m.text")))
      (neoment-room-test-emote room "$b" "@bob:s" "nods" (neoment-room-test-ts 9 1 0)
                               :replying-to (copy-neoment-message alice))
      (should (equal (last (neoment-room-test-displayed "!r:s") 3)
                     '("09:01:00                 Bob ┃ Alice:" "┃ hi" "* Bob nods"))))))

(ert-deftest neoment-room-emote-edited ()
  (neoment-room-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$a" :ts 10 :sender "@alice:s"
                              :content '((msgtype . "m.emote") (body . "waves"))))
    (neoment-events-handle
     room (neoment-room-test-edit-event "$e" "$a" "m.emote" "waves hello" 20 "@alice:s"))
    (should (string-suffix-p " Alice * Alice waves hello (edited)"
                             (car (last (neoment-room-test-displayed "!r:s")))))))

(ert-deftest neoment-room-emote-edited-to-text ()
  (neoment-room-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$a" :ts 10 :sender "@alice:s"
                              :content '((msgtype . "m.emote") (body . "waves"))))
    (should (string-search "* Alice waves" (neoment-room-test-plain "!r:s")))
    (neoment-events-handle
     room (neoment-room-test-edit-event "$e" "$a" "m.text" "hello" 20 "@alice:s"))
    (should (string-suffix-p " Alice hello (edited)"
                             (car (last (neoment-room-test-displayed "!r:s")))))
    (should-not (string-search "* Alice" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-emote-redacted ()
  (neoment-room-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$a" :ts 10 :sender "@alice:s"
                              :content '((msgtype . "m.emote") (body . "waves"))))
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x" :ts 20 :sender "@alice:s"
                              :content '((redacts . "$a"))))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (string-search "[Redacted]" text))
      (should-not (string-search "* Alice" text)))))

(ert-deftest neoment-room-emote-in-thread ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@bob:s" "root" (neoment-room-test-ts 9 0 0)
                           :thread-replies-count 1)
    (neoment-room-test-emote room "$t" "@alice:s" "waves" (neoment-room-test-ts 9 1 0)
                             :thread-root-id "$root")
    (should (member "09:01:00               Alice * Alice waves"
                    (neoment-room-test-displayed "!r:s" "$root")))))

(ert-deftest neoment-room-emote-copy-and-navigation ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@bob:s" "hi" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-emote room "$b" "@alice:s" "waves" (neoment-room-test-ts 9 1 0))
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "waves")
        (let ((kill-ring nil))
          (copy-region-as-kill (line-beginning-position) (line-end-position))
          (should (equal (car kill-ring) "waves")))
        ;; `n' from the previous message lands on `*', and `C-f' moves.
        (goto-char (point-min))
        (search-forward "hi")
        (neoment-room-next-message)
        (should (eq (char-after) ?*))
        (should (equal (get-text-property (point) 'neoment-message) "$b"))
        (let ((pos (point)))
          (forward-char 1)
          (should (> (point) pos))))
      (kill-buffer buffer))))

(ert-deftest neoment-room-emote-reply-quote ()
  (neoment-room-test
    (let ((alice (neoment-room-test-emote room "$a" "@alice:s" "waves"
                                          (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-msg room "$b" "@bob:s" "hi" (neoment-room-test-ts 9 1 0)
                             :replying-to (copy-neoment-message alice))
      (should (equal (last (neoment-room-test-displayed "!r:s") 3)
                     '("09:01:00                 Bob ┃ Alice:" "┃ * Alice waves" "hi")))
      (let* ((text (neoment-room-render "!r:s"))
             (quote (string-search "┃ * Alice waves" text)))
        (should (get-text-property (+ quote 2) 'neoment-decoration text))
        (should-not (get-text-property (string-search "waves" text quote)
                                       'neoment-decoration text))))))

;; A quoted sender outside the timeline takes no face, so the faces
;; of later senders do not shift.
(ert-deftest neoment-room-emote-reply-quote-assigns-no-face ()
  (neoment-room-test
    (let ((zed (neoment-message--create :id "$z" :sender "@zed:s" :content "waves"
                                        :timestamp (neoment-room-test-ts 8 0 0)
                                        :msgtype "m.emote")))
      (neoment-room-test-msg room "$b" "@bob:s" "hi" (neoment-room-test-ts 9 1 0)
                             :replying-to zed)
      (let* ((text (neoment-room-render "!r:s"))
             (quote (string-search "┃ * " text)))
        (should quote)
        (should-not (gethash "@zed:s" (neoment-room-sender-faces room)))
        (should (equal (hash-table-count (neoment-room-sender-faces room)) 1))
        (should (equal (ensure-list (get-text-property (+ quote 4) 'face text))
                       '(neoment-comment)))))))

;; A quoted emote keeps the face its sender has in the timeline.
(ert-deftest neoment-room-emote-reply-quote-keeps-face ()
  (neoment-room-test
    (let ((alice (neoment-room-test-emote room "$a" "@alice:s" "waves"
                                          (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-msg room "$b" "@bob:s" "hi" (neoment-room-test-ts 9 1 0)
                             :replying-to (copy-neoment-message alice))
      (let* ((text (neoment-room-render "!r:s"))
             (quote (string-search "┃ * Alice" text)))
        (should (memq (neoment-room--sender-face room "@alice:s")
                      (ensure-list (get-text-property (+ quote 4) 'face text))))))))

;; Attachment reply quotes (issue #224)

(defun neoment-room-test-attachment-reply (room body attachment &rest props)
  "Add to ROOM Alice's message BODY with ATTACHMENT and Bob's reply `ok'.
PROPS are added to the reply."
  (let ((alice (neoment-room-test-msg room "$a" "@alice:s" body (neoment-room-test-ts 9 0 0)
                                      :attachment attachment)))
    (apply #'neoment-room-test-msg room "$b" "@bob:s" "ok" (neoment-room-test-ts 9 1 0)
           :replying-to (copy-neoment-message alice) props)))

(defun neoment-room-test-audio-bubble (&optional name)
  "Return the bubble of a 5000 ms, 2048 bytes audio with file NAME."
  (neoment-room-test-bubble (concat (neoment-icon 'audio) "  Audio" (and name (concat ": " name))
                                    " │ 00:05 │ 2.00 KB")))

(ert-deftest neoment-room-attachment-reply-quote-empty-body ()
  (neoment-room-test
    (neoment-room-test-attachment-reply room "" '(:type audio :duration 5000 :size 2048))
    (should (equal (last (neoment-room-test-displayed "!r:s") 3)
                   (list "09:01:00                 Bob ┃ Alice:"
                         (concat "┃ " (neoment-room-test-audio-bubble))
                         "ok")))
    (let* ((text (neoment-room-render "!r:s"))
           (quote (string-search (concat "┃ " (neoment-room-test-audio-bubble)) text))
           (audio (string-search "Audio" text quote)))
      (should-not (get-text-property quote 'neoment-decoration text))
      (should (get-text-property audio 'neoment-decoration text))
      (should (equal (get-text-property audio 'neoment-message text) "$b"))
      ;; The bubble face stays above the quote face.
      (should (equal (get-text-property audio 'face text)
                     '(neoment-bubble-content neoment-comment))))))

(ert-deftest neoment-room-attachment-reply-quote-caption ()
  (neoment-room-test
    (neoment-room-test-attachment-reply room "Voice message"
                                        '(:type audio :duration 5000 :size 2048))
    (should (equal (last (neoment-room-test-displayed "!r:s") 4)
                   (list "09:01:00                 Bob ┃ Alice:"
                         (concat "┃ " (neoment-room-test-audio-bubble))
                         "┃ Voice message"
                         "ok")))))

(ert-deftest neoment-room-attachment-reply-quote-filename ()
  (neoment-room-test
    (neoment-room-test-attachment-reply
     room "s.ogg" '(:type audio :filename "s.ogg" :duration 5000 :size 2048))
    (should (equal (last (neoment-room-test-displayed "!r:s") 3)
                   (list "09:01:00                 Bob ┃ Alice:"
                         (concat "┃ " (neoment-room-test-audio-bubble "s.ogg"))
                         "ok")))))

;; A newline in the file name splits neither the bubble nor its quote.
(ert-deftest neoment-room-attachment-reply-quote-newline-in-name ()
  (pcase-dolist (`(,body ,attachment ,label)
                 `(("a\nb.ogg" (:type audio :filename "a\nb.ogg" :duration 5000 :size 2048)
                    ,(neoment-room-test-audio-bubble "a b.ogg"))
                   ("a\n\nb.png" (:type image :mimetype "image/png")
                    ,(neoment-room-test-bubble
                      (concat (neoment-icon 'image) "  Image: a b.png")))))
    (neoment-room-test
      (neoment-room-test-attachment-reply room body attachment)
      (let ((lines (last (neoment-room-test-displayed "!r:s") 4)))
        (should (string-suffix-p (concat " Alice " label) (car lines)))
        (should (equal (cdr lines)
                       (list "09:01:00                 Bob ┃ Alice:"
                             (concat "┃ " label)
                             "ok")))))))

(ert-deftest neoment-room-attachment-reply-quote-image ()
  (neoment-room-test
    (neoment-room-test-attachment-reply
     room "look at this" '(:type image :filename "cat.png" :mimetype "image/png"))
    (should (equal (last (neoment-room-test-displayed "!r:s") 4)
                   (list "09:01:00                 Bob ┃ Alice:"
                         (concat "┃ " (neoment-room-test-bubble
                                       (concat (neoment-icon 'image) "  Image: cat.png")))
                         "┃ look at this"
                         "ok")))))

;; The bubble line of a message's own attachment anchors its inline image.
(ert-deftest neoment-room-image-anchor-line ()
  (neoment-room-test
    (let ((image '(:type image :filename "a.png" :mimetype "image/png")))
      (neoment-room-test-attachment-reply room "a.png" image
                                          :content "b.png"
                                          :attachment '(:type image :filename "b.png"
                                                              :mimetype "image/png"))
      (neoment-room-test-msg room "$c" "@carol:s" "text" (neoment-room-test-ts 9 2 0))
      (let* ((text (neoment-room-render "!r:s"))
             (anchors nil)
             (pos 0))
        ;; Every line start with the anchor: its message and text.
        (while pos
          (when (get-text-property pos 'neoment-image-anchor text)
            (push (cons (get-text-property pos 'neoment-message text)
                        (neoment-test-display
                         (substring text pos (string-search "\n" text pos))))
                  anchors))
          (setq pos (let ((nl (string-search "\n" text pos))) (and nl (1+ nl)))))
        (setq anchors (nreverse anchors))
        (should (equal (mapcar #'car anchors) '("$a" "$b")))
        ;; The plain image's bubble is its header line.
        (should (string-search "Image: a.png" (cdr (nth 0 anchors))))
        (should (string-search "Alice" (cdr (nth 0 anchors))))
        ;; The reply's own bubble, not its header or the quoted bubble.
        (should (equal (cdr (nth 1 anchors))
                       (neoment-room-test-bubble
                        (concat (neoment-icon 'image) "  Image: b.png"))))
        ;; The quoted bubble line of the reply has no anchor.
        (let* ((quoted (string-search "Image: a.png" text
                                      (1+ (string-search "Image: a.png" text))))
               (bol (1+ (cl-position ?\n text :end quoted :from-end t))))
          (should (string-prefix-p "┃ " (substring text bol quoted)))
          (should (eq (get-text-property bol 'neoment-reply-quote text) t))
          (should-not (get-text-property bol 'neoment-image-anchor text)))))))

;; A truncated quote, cut or expanded, keeps the anchor on the reply's bubble.
(ert-deftest neoment-room-image-anchor-truncated-quote ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "one\ntwo\nthree\nfour\nfive"
                           (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$b" "@bob:s" "b.png" (neoment-room-test-ts 9 1 0)
                           :replying-to (copy-neoment-message
                                         (gethash "$a" (neoment-room-messages room)))
                           :attachment '(:type image :filename "b.png" :mimetype "image/png"))
    (dolist (expanded '(nil ("$b")))
      (ert-info ((format "expanded: %S" expanded))
        (let* ((neoment-room--expanded-quotes expanded)
               (text (neoment-room-render "!r:s"))
               (anchors nil)
               (pos 0))
          (while pos
            (when (get-text-property pos 'neoment-image-anchor text)
              (push (cons pos (neoment-test-display
                               (substring text pos (string-search "\n" text pos))))
                    anchors))
            (setq pos (let ((nl (string-search "\n" text pos))) (and nl (1+ nl)))))
          (should (= (length anchors) 1))
          (should (equal (cdr (car anchors))
                         (neoment-room-test-bubble
                          (concat (neoment-icon 'image) "  Image: b.png"))))
          (should (equal (get-text-property (car (car anchors)) 'neoment-message text) "$b"))
          ;; The last quote line, just above, is cut or full.
          (let* ((bol (car (car anchors)))
                 (prev (1+ (or (cl-position ?\n text :end (1- bol) :from-end t) -1)))
                 (line (neoment-test-display (substring text prev (1- bol)))))
            (should (string-suffix-p (if expanded "five" "three…") line))))))))

(ert-deftest neoment-room-attachment-reply-quote-copy ()
  (neoment-room-test
    (neoment-room-test-attachment-reply room "" '(:type audio :duration 5000 :size 2048))
    (let ((buffer (neoment-room-test-buffer)))
      (unwind-protect
          (with-current-buffer buffer
            (goto-char (point-min))
            (search-forward "┃ Alice:")
            (forward-line 1)
            (should (search-forward "Audio" (line-end-position) t))
            (should (equal (filter-buffer-substring (line-beginning-position)
                                                    (line-end-position))
                           "┃ ")))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-attachment-reply-quote-in-thread ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@bob:s" "root" (neoment-room-test-ts 8 0 0)
                           :thread-replies-count 1)
    (neoment-room-test-attachment-reply room "" '(:type audio :duration 5000 :size 2048)
                                        :thread-root-id "$root")
    (should (equal (last (neoment-room-test-displayed "!r:s" "$root") 3)
                   (list "09:01:00                 Bob ┃ Alice:"
                         (concat "┃ " (neoment-room-test-audio-bubble))
                         "ok")))))

(defun neoment-room-test-audio-event ()
  "Return Alice's audio event $a with an empty body."
  (neoment-test-event "m.room.message" :id "$a" :ts 10 :sender "@alice:s"
                      :content '((msgtype . "m.audio") (body . "") (url . "mxc://s/a")
                                 (info . ((duration . 5000) (size . 2048))))))

(defun neoment-room-test-reply-event ()
  "Return Bob's reply `ok' to the event $a."
  (neoment-test-event "m.room.message" :id "$b" :ts 20 :sender "@bob:s"
                      :content '((msgtype . "m.text") (body . "ok")
                                 (m.relates_to . ((m.in_reply_to . ((event_id . "$a"))))))))

(ert-deftest neoment-room-attachment-reply-quote-redacted ()
  (neoment-room-test
    (neoment-events-handle room (neoment-room-test-audio-event))
    (neoment-events-handle room (neoment-room-test-reply-event))
    (should (member (concat "┃ " (neoment-room-test-audio-bubble))
                    (neoment-room-test-displayed "!r:s")))
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x" :ts 30 :sender "@alice:s"
                              :content '((redacts . "$a"))))
    (should (equal (last (neoment-room-test-displayed "!r:s") 2) '("┃ [Redacted]" "ok")))
    (should-not (string-search "Audio" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-attachment-reply-quote-not-loaded ()
  (neoment-room-test
    (neoment-events-handle room (neoment-room-test-reply-event))
    (should (string-suffix-p " Bob ┃ …" (car (last (neoment-room-test-displayed "!r:s") 2))))
    (let ((request (seq-find (lambda (r) (string-search "/event/" (plist-get r :url)))
                             neoment-test--requests)))
      (funcall (plist-get request :callback) (list :ok (neoment-room-test-audio-event))))
    (let ((lines (last (neoment-room-test-displayed "!r:s") 3)))
      (should (string-suffix-p " Bob ┃ Alice:" (car lines)))
      (should (equal (cdr lines)
                     (list (concat "┃ " (neoment-room-test-audio-bubble)) "ok"))))))

(ert-deftest neoment-room-emote-with-attachment ()
  (neoment-room-test
    (neoment-room-test-emote room "$a" "@alice:s" "p.png" (neoment-room-test-ts 9 0 0)
                             :attachment '(:type image :filename "p.png" :mimetype "image/png"))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (string-search "p.png" text))
      (should-not (string-search "* Alice" text)))))

(ert-deftest neoment-room-notice-with-attachment ()
  (neoment-room-test
    (neoment-room-test-notice-msg room "$n" "@bot:s" "p.png" (neoment-room-test-ts 9 0 0)
                                  :attachment '(:type image :filename "p.png"
                                                :mimetype "image/png"))
    (let ((text (neoment-room-render "!r:s")))
      (should (string-search "p.png" text))
      (should-not (memq 'neoment-notice (neoment-room-test-face-at text "p.png"))))))

(ert-deftest neoment-room-notice-muted ()
  (neoment-room-test
    (neoment-room-test-notice-msg room "$n" "@bot:s" "Build passed" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 1 0)
                           :msgtype "m.text")
    (let ((text (neoment-room-render "!r:s")))
      (should (string-suffix-p " Build passed" (cadr (neoment-room-test-displayed "!r:s"))))
      (should (memq 'neoment-notice (neoment-room-test-face-at text "Build passed")))
      (should-not (memq 'neoment-notice (neoment-room-test-face-at text "hi"))))
    ;; The face differs from the comment face.
    (should-not (equal (face-attribute 'neoment-notice :inherit)
                       (face-attribute 'neoment-comment :inherit)))))

(ert-deftest neoment-room-notice-keeps-styling ()
  (neoment-room-test
    (neoment-room-test-notice-msg room "$n" "@bot:s" "Build failed" (neoment-room-test-ts 9 0 0)
                                  :formatted-content "Build <strong>failed</strong>")
    (let* ((text (neoment-room-render "!r:s"))
           (faces (neoment-room-test-face-at text "failed")))
      (should (memq 'neoment-bold faces))
      (should (memq 'neoment-notice faces))
      ;; The notice face is beneath the bold face.
      (should (< (cl-position 'neoment-bold faces) (cl-position 'neoment-notice faces))))))

(ert-deftest neoment-room-notice-reply ()
  (neoment-room-test
    (let ((alice (neoment-room-test-msg room "$a" "@alice:s" "deploy"
                                        (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-notice-msg room "$n" "@bot:s" "ok" (neoment-room-test-ts 9 1 0)
                                    :replying-to (copy-neoment-message alice))
      (let ((text (neoment-room-render "!r:s")))
        (should (memq 'neoment-comment (neoment-room-test-face-at text "┃ deploy")))
        (should-not (memq 'neoment-notice (neoment-room-test-face-at text "┃ deploy")))
        (should (memq 'neoment-notice (neoment-room-test-face-at text "ok")))))))

(ert-deftest neoment-room-notice-reply-quote ()
  (neoment-room-test
    (let ((bot (neoment-room-test-notice-msg room "$n" "@bot:s" "Build passed"
                                             (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-msg room "$a" "@alice:s" "thanks" (neoment-room-test-ts 9 1 0)
                             :replying-to (copy-neoment-message bot))
      (let* ((text (neoment-room-render "!r:s"))
             (faces (neoment-room-test-face-at text "┃ Build passed")))
        (should (member "┃ Build passed" (neoment-room-test-displayed "!r:s")))
        (should (memq 'neoment-comment faces))
        (should-not (memq 'neoment-notice faces))))))

(ert-deftest neoment-room-notice-edited-to-text ()
  (neoment-room-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$n" :ts 10 :sender "@bot:s"
                              :content '((msgtype . "m.notice") (body . "ok"))))
    (should (memq 'neoment-notice
                  (neoment-room-test-face-at (neoment-room-render "!r:s") "ok")))
    (neoment-events-handle
     room (neoment-room-test-edit-event "$e" "$n" "m.text" "fine" 20 "@bot:s"))
    (should-not (memq 'neoment-notice
                      (neoment-room-test-face-at (neoment-room-render "!r:s") "fine")))))

;;;; Cut reply quotes

(defun neoment-room-test-cut (body)
  "Return the lines of the quoted BODY after the limit, or nil when they fit."
  (mapcar #'substring-no-properties
          (neoment-room--truncate-quote
           (split-string (neoment-room--style-body body) "\n" t))))

(defun neoment-room-test-quote (room quoted &rest props)
  "Add Bob's reply `ok' to Alice's message QUOTED with PROPS to ROOM.
Return the quoted message."
  (let ((orig (apply #'neoment-room-test-msg room "$a" "@alice:s" quoted
                     (neoment-room-test-ts 9 0 0) props)))
    (neoment-room-test-msg room "$b" "@bob:s" "ok" (neoment-room-test-ts 9 1 0)
                           :replying-to (copy-neoment-message orig))
    orig))

(defun neoment-room-test-quote-lines (&optional thread)
  "Return the quote lines shown in !r:s (THREAD), without their margin."
  (seq-keep (lambda (line)
              (let ((start (string-search "┃" line)))
                (and start (substring line start))))
            (neoment-room-test-displayed "!r:s" thread)))

(ert-deftest neoment-room-truncate-quote ()
  (neoment-room-test
    (should (= (default-value 'neoment-reply-quote-max-lines) 3))
    (should (equal (neoment-room-test-cut "one\ntwo\nthree\nfour\nfive")
                   '("one" "two" "three…")))
    (should-not (neoment-room-test-cut "one\ntwo\n\nthree"))
    ;; Long lines
    (should-not (neoment-room-test-cut (make-string 240 ?x)))
    (should (equal (neoment-room-test-cut (make-string 1000 ?x))
                   (list (concat (make-string 240 ?x) "…"))))
    (should (equal (neoment-room-test-cut (concat "hi\n" (make-string 500 ?x)))
                   (list "hi" (concat (make-string 160 ?x) "…"))))
    (should (equal (neoment-room-test-cut (concat (make-string 161 ?x) "\nend"))
                   (list (concat (make-string 161 ?x) "…"))))
    ;; Wide and zero-width characters
    (should-not (neoment-room-test-cut (make-string 120 ?漢)))
    (should (equal (neoment-room-test-cut (make-string 121 ?漢))
                   (list (concat (make-string 120 ?漢) "…"))))
    (should (equal (neoment-room-test-cut (concat (make-string 240 ?e) "́x"))
                   (list (concat (make-string 240 ?e) "́…"))))
    ;; Other limits
    (let ((neoment-reply-quote-max-lines nil))
      (should-not (neoment-room-test-cut (make-string 1000 ?x))))
    (dolist (limit '(0 -1 1))
      (let ((neoment-reply-quote-max-lines limit))
        (should (equal (neoment-room-test-cut "one\ntwo") '("one…")))))))

(ert-deftest neoment-room-truncate-quote-hidden-markup ()
  (neoment-room-test
    (let ((link (concat "see [docs](https://example.org/" (make-string 300 ?x) ")"))
          (bold (concat "**" (make-string 240 ?x) "**")))
      (let ((neoment-room-hide-markup t))
        (should-not (neoment-room-test-cut link))
        (should-not (neoment-room-test-cut bold)))
      (let ((neoment-room-hide-markup nil))
        (should (equal (neoment-room-test-cut link)
                       (list (concat (substring link 0 240) "…"))))
        (should (equal (neoment-room-test-cut bold)
                       (list (concat (substring bold 0 240) "…"))))))))

;; Lines without visible text take no rows and are not what `…' stands for.
(ert-deftest neoment-room-truncate-quote-blank-lines ()
  (neoment-room-test
    (let ((neoment-room-hide-markup t))
      (dolist (body (list "one\n```\nfoo\n```" "```\na\nb\n```" "```\na\nb\nc\n```"
                          "one\n \n\t\n\u00a0\ntwo\n\u00a0 \nthree\n\u00a0"
                          (concat (make-string 240 ?x) " \u00a0\n ")))
        (ert-info (body)
          (should-not (neoment-room-test-cut body))))
      (should (equal (neoment-room-test-cut "```\na\nb\nc\nd\n```") '("a" "b" "c…")))
      (should (equal (neoment-room-test-cut "one\n\u00a0\ntwo\n \nthree\nfour")
                     '("one" "two" "three…")))
      (should (equal (neoment-room-test-cut (concat (make-string 300 ?\s) "x"))
                     (list (concat (make-string 240 ?\s) "…"))))
      (let ((neoment-reply-quote-max-lines 1))
        (should-not (neoment-room-test-cut "```\nfoo\n```"))
        (should (equal (neoment-room-test-cut "```\nfoo\nbar\n```") '("foo…")))))
    (let ((neoment-room-hide-markup nil))
      (should (equal (neoment-room-test-cut "one\n```\nfoo\n```")
                     '("one" "```" "foo…"))))))

(ert-deftest neoment-room-reply-quote-limit ()
  (neoment-room-test
    (neoment-room-test-quote room "one\ntwo\nthree\nfour\nfive")
    (should (equal (last (neoment-room-test-displayed "!r:s") 5)
                   '("09:01:00                 Bob ┃ Alice:" "┃ one" "┃ two" "┃ three…" "ok")))
    (let ((neoment-reply-quote-max-lines 0))
      (should (equal (neoment-room-test-quote-lines) '("┃ Alice:" "┃ one…"))))
    (let ((neoment-reply-quote-max-lines nil))
      (should (equal (neoment-room-test-quote-lines)
                     '("┃ Alice:" "┃ one" "┃ two" "┃ three" "┃ four" "┃ five"))))
    (neoment-room-test-quote room "one\ntwo\nthree")
    (should (equal (neoment-room-test-quote-lines)
                   '("┃ Alice:" "┃ one" "┃ two" "┃ three")))
    ;; HTML body
    (neoment-room-test-quote room "plain" :formatted-content
                             "<p>one</p><p>two</p><p>three</p><p>four</p>")
    (should (equal (neoment-room-test-quote-lines)
                   '("┃ Alice:" "┃ one" "┃ two" "┃ three…")))))

(ert-deftest neoment-room-reply-quote-limit-placeholder ()
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "ok" (neoment-room-test-ts 9 1 0)
                           :replying-to (neoment-message--create :id "$x" :placeholder t))
    (should (equal (neoment-room-test-quote-lines) '("┃ …")))))

(ert-deftest neoment-room-reply-quote-limit-emote ()
  (neoment-room-test
    (neoment-room-test-quote room (make-string 240 ?x) :msgtype "m.emote")
    (should (equal (neoment-room-test-quote-lines)
                   (list "┃ Alice:" (concat "┃ * Alice " (make-string 240 ?x)))))
    (neoment-room-test-quote room (make-string 241 ?x) :msgtype "m.emote")
    (should (equal (neoment-room-test-quote-lines)
                   (list "┃ Alice:" (concat "┃ * Alice " (make-string 240 ?x) "…"))))))

;; The bubble of a quoted attachment is neither counted nor cut.
(ert-deftest neoment-room-reply-quote-limit-attachment ()
  (neoment-room-test
    (let* ((name (concat (make-string 300 ?n) ".ogg"))
           (attachment (list :type 'audio :filename name :duration 5000 :size 2048))
           (bubble (concat "┃ " (neoment-room-test-audio-bubble name)))
           (buffer nil))
      (cl-flet ((toggle-at (text)
                  (goto-char (point-min))
                  (search-forward text)
                  (setq neoment-test--messages nil)
                  (neoment-room-toggle-reply-quote)))
        ;; Long caption
        (neoment-room-test-attachment-reply room "one\ntwo\nthree\nfour" attachment)
        (should (equal (neoment-room-test-quote-lines)
                       (list "┃ Alice:" bubble "┃ one" "┃ two" "┃ three…")))
        (setq buffer (neoment-room-test-buffer))
        (unwind-protect
            (with-current-buffer buffer
              (toggle-at "┃ two")
              (should (= (how-many "┃ four$" (point-min) (point-max)) 1))
              (should (= (how-many "┃ .*Audio: n" (point-min) (point-max)) 1))
              (should (= (how-many "…" (point-min) (point-max)) 0))
              ;; From the bubble itself
              (toggle-at "┃ Alice:")
              (toggle-at "┃ one")
              (forward-line -1)
              (neoment-room-toggle-reply-quote)
              (should (= (how-many "┃ three…$" (point-min) (point-max)) 1))
              (should (string-search "Audio: n" (thing-at-point 'line t)))
              ;; No caption
              (neoment-room-test-attachment-reply room name attachment)
              (neoment-room-render-buffer)
              (should (equal (neoment-room-test-quote-lines) (list "┃ Alice:" bubble)))
              (toggle-at "┃ Alice:")
              (should (neoment-test-message-p "The reply quote is already shown in full"))
              (should-not neoment-room--expanded-quotes))
          (kill-buffer buffer))))))

(ert-deftest neoment-room-reply-quote-cut-styling ()
  (neoment-room-test
    (let ((neoment-room-hide-markup t)
          (start (make-string 230 ?a))
          (rest (make-string 50 ?b))
          (mention "[Bob](https://matrix.to/#/@bob:s)"))
      (cl-flet ((cut-quote (body)
                  (neoment-room-test-quote room body)
                  (let* ((text (neoment-room-render "!r:s"))
                         (beg (1+ (string-search "┃" text (string-search "┃ Alice:" text)))))
                    (setq beg (string-search "┃" text beg))
                    (substring text beg (string-search "\n" text beg)))))
        ;; Bold across the cut
        (let ((line (cut-quote (concat start "**" rest "**"))))
          (should (equal (neoment-room-test-visible line)
                         (concat "┃ " start (make-string 10 ?b) "…")))
          (should (memq 'neoment-bold (neoment-room-test-faces line "b…")))
          (let ((dots (string-search "…" line)))
            (should (equal (ensure-list (get-text-property dots 'face line))
                           '(neoment-comment)))
            (should (get-text-property dots 'neoment-decoration line))))
        ;; Link across the cut
        (let ((line (cut-quote (concat start "[" rest "](https://example.org/full)"))))
          (should (equal (neoment-room-test-visible line)
                         (concat "┃ " start (make-string 10 ?b) "…")))
          (should (equal (get-text-property (string-search "b…" line) 'neoment-link line)
                         "https://example.org/full")))
        ;; Mention in the shown part
        (let* ((line (cut-quote (concat mention " " start rest)))
               (full (neoment-room--style-body mention)))
          (should (string-suffix-p "…" line))
          (should (memq (car (neoment-room-test-faces full "Bob"))
                        (neoment-room-test-faces line "Bob"))))))))

(ert-deftest neoment-room-reply-quote-copy-cut-line ()
  (neoment-room-test
    (neoment-room-test-quote room "one\ntwo\nthree\nfour")
    (let ((buffer (neoment-room-test-buffer)))
      (with-current-buffer buffer
        (goto-char (point-min))
        (search-forward "┃ three…")
        (should (equal (filter-buffer-substring (line-beginning-position)
                                                (line-end-position))
                       "┃ three")))
      (kill-buffer buffer))))

;; A room and a thread buffer keep their own expanded quotes, which
;; survive new messages, renders and edits.
(ert-deftest neoment-room-reply-quote-expanded-persists ()
  (neoment-room-test
    (let* ((buffers (neoment-room-test--open-room-and-thread room))
           (quoted (neoment-message--create :id "$q" :sender "@alice:s"
                                            :content "one\ntwo\nthree\nfour")))
      (neoment-room-test-msg room "$r" "@bob:s" "long reply" 40
                             :thread-root-id "$a" :replying-to quoted)
      (neoment-room-test-msg room "$s" "@bob:s" "other reply" 50 :replying-to quoted)
      (neoment-room-test-msg room "$u" "@bob:s" "thread reply" 60
                             :thread-root-id "$a" :replying-to quoted)
      (unwind-protect
          (cl-flet ((full-count ()
                      (neoment-room-render-buffer)
                      (how-many "^.*┃ four$" (point-min) (point-max)))
                    (cut-count ()
                      (how-many "┃ three…$" (point-min) (point-max)))
                    (toggle (text)
                      (neoment-room-render-buffer)
                      (goto-char (point-min))
                      (search-forward text)
                      (neoment-room-toggle-reply-quote)))
            (with-current-buffer (cdr buffers)
              (should (= (full-count) 0))
              (should (= (cut-count) 2))
              (toggle "long reply")
              (should (= (full-count) 1))
              (should (= (cut-count) 1)))
            (with-current-buffer (car buffers)
              (should (= (full-count) 0))
              (should (= (cut-count) 1))
              (toggle "other reply")
              (should (= (full-count) 1)))
            (neoment-events-handle-multiple
             room (list (neoment-test-event "m.room.message" :id "$new" :ts 70
                                            :content '((msgtype . "m.text") (body . "new")))
                        (neoment-room-test-edit-event "$e" "$s" "m.text" "edited reply"
                                                      80 "@bob:s")))
            (should (equal (neoment-message-id (neoment-room-get-message room "$s"))
                           "$e"))
            (with-current-buffer (car buffers)
              (should (= (full-count) 1))
              (should (string-search "edited reply" (buffer-string)))
              (should (string-search "new" (buffer-string)))
              (toggle "edited reply")
              (should (= (full-count) 0)))
            (with-current-buffer (cdr buffers)
              (should (= (full-count) 1))))
        (kill-buffer (car buffers))
        (kill-buffer (cdr buffers))))))

;;;; Pinned messages (issue #305)

(defun neoment-room-test-line-of (room-id text)
  "Return the displayed line of ROOM-ID holding TEXT."
  (seq-find (lambda (line) (string-search text line))
            (neoment-room-test-displayed room-id)))

(ert-deftest neoment-room-render-pinned-indicator ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first\nsecond" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$b" "@bob:s" "other" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-msg room "$c" "@bob:s" "changed" (neoment-room-test-ts 9 2 0)
                           :edit-data '(:id "$c" :timestamp 2))
    (setf (neoment-room-pinned-events room) '("$a" "$c"))
    (should (string-suffix-p "second (pinned)" (neoment-room-test-line-of "!r:s" "second")))
    (should-not (string-search "(pinned)" (neoment-room-test-line-of "!r:s" "first")))
    (should-not (string-search "(pinned)" (neoment-room-test-line-of "!r:s" "other")))
    (should (string-suffix-p "changed (edited) (pinned)"
                             (neoment-room-test-line-of "!r:s" "changed")))
    ;; The indicator is a decoration: left out of copied text.
    (let ((buffer (neoment-room-test-buffer)))
      (unwind-protect
          (with-current-buffer buffer
            (goto-char (point-min))
            (search-forward "second")
            (should (equal (filter-buffer-substring (line-beginning-position)
                                                    (line-end-position))
                           "second"))
            (should (equal (get-text-property (1- (line-end-position)) 'neoment-message)
                           "$a")))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-render-pinned-indicator-goes-after-sync ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-pinned-events room) '("$a"))
    (should (string-search "hello (pinned)" (neoment-room-test-plain "!r:s")))
    (should (neoment-events-handle
             room (neoment-test-event "m.room.pinned_events" :id "$p" :sender "@bob:s"
                                      :state-key "" :ts (neoment-room-test-ts 9 5 0)
                                      :content '((pinned)))))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should-not (string-search "(pinned)" text))
      (should (string-search "Bob unpinned a message" text)))))

(ert-deftest neoment-room-pin-notice-ret ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$n1" "@bob:s" "Bob pinned a message"
                           (neoment-room-test-ts 9 1 0) :is-state t :pinned-id "$a")
    (neoment-room-test-msg room "$n2" "@bob:s" "Bob changed the pinned messages"
                           (neoment-room-test-ts 9 2 0) :is-state t)
    (neoment-room-test-msg room "$z" "@alice:s" "after" (neoment-room-test-ts 9 3 0))
    ;; A read-only render has no keymap on the notice.
    (let* ((text (neoment-room-render-room room nil t))
           (pos (string-search "Bob pinned" text)))
      (should pos)
      (should-not (get-text-property pos 'keymap text)))
    (let ((buffer (neoment-room-test-buffer))
          (called nil))
      (unwind-protect
          (with-current-buffer buffer
            (cl-letf (((symbol-function 'neoment-room--goto-pinned)
                       (lambda (room-id id message)
                         (push (list room-id id (neoment-message-id message)) called)))
                      ((symbol-function 'neoment-room-compose)
                       (lambda () (interactive) (push 'compose called))))
              (call-interactively (neoment-room-test-key-at "Bob pinned"))
              (should (equal called '(("!r:s" "$a" "$a"))))
              (setq called nil)
              (call-interactively (neoment-room-test-key-at "Bob changed"))
              (call-interactively (neoment-room-test-key-at "hello"))
              ;; The start of the line after the notice composes too.
              (neoment-room-test-key-at "Bob changed")
              (forward-line 0)
              (call-interactively (key-binding (kbd "RET")))
              (should (equal called '(compose compose compose)))))
        (kill-buffer buffer)))))

(defmacro neoment-room-test-pin-history (pages &rest body)
  "Run BODY in a room buffer `buffer' whose history requests answer PAGES.
PAGES is a list of history page results, served in order; `served'
counts the pages requested and `questions' collects the questions."
  (declare (indent 1))
  `(let ((pages ,pages)
         (served 0)
         (questions nil))
     (neoment-test-with-http
         (lambda (args)
           (if (not (string-search "/messages" (plist-get args :url)))
               'pending
             (cl-incf served)
             (or (pop pages) (error "No more pages"))))
       (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t)))
         (save-window-excursion
           (let ((buffer (neoment-room-test-buffer)))
             (unwind-protect
                 (progn (switch-to-buffer buffer)
                        (with-current-buffer buffer ,@body))
               (kill-buffer buffer))))))))

(defun neoment-room-test-page (end &rest events)
  "Return a history page result with the token END and EVENTS."
  `(:ok ((end . ,end) (chunk . ,events))))

(defun neoment-room-test-page-msg (id ts)
  "Return an `m.room.message' event ID at TS."
  `((type . "m.room.message") (event_id . ,id) (sender . "@alice:s")
    (origin_server_ts . ,ts) (content . ((msgtype . "m.text") (body . ,id)))))

(defun neoment-room-test-context (event &rest props)
  "Return a /context result around EVENT.
PROPS are :before (newest first), :after, :state, :start and :end; a
missing :start or :end is \"s1\" or \"e1\", and an explicit nil leaves it
out of the answer."
  `(:ok ((event . ,event)
         (events_before . ,(plist-get props :before))
         (events_after . ,(plist-get props :after))
         (state . ,(plist-get props :state))
         ,@(let ((start (if (plist-member props :start) (plist-get props :start) "s1")))
             (and start `((start . ,start))))
         ,@(let ((end (if (plist-member props :end) (plist-get props :end) "e1")))
             (and end `((end . ,end)))))))

(defmacro neoment-room-test-window (contexts pages &rest body)
  "Run BODY in the selected room buffer `buffer' of !r:s.
/context requests are answered by CONTEXTS and history requests by
PAGES, in order; a `pending' answer, or the end of the list, keeps a
request unanswered.  `questions' collects the `y-or-n-p' questions."
  (declare (indent 2))
  `(let ((contexts ,contexts)
         (pages ,pages)
         (questions nil))
     (neoment-test-with-http
         (lambda (args)
           (let ((url (plist-get args :url)))
             (cond
              ((string-search "/context/" url) (or (pop contexts) 'pending))
              ((string-search "/messages" url) (or (pop pages) 'pending))
              (t 'pending))))
       (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t)))
         (save-window-excursion
           (let ((buffer (neoment-room-test-buffer)))
             (unwind-protect
                 (progn (switch-to-buffer buffer)
                        (with-current-buffer buffer ,@body))
               (when (buffer-live-p buffer) (kill-buffer buffer)))))))))

(defconst neoment-room-test-pinned-path
  "/_matrix/client/v3/rooms/%21r%3As/state/m.room.pinned_events/")

(ert-deftest neoment-room-fetch-pinned ()
  (neoment-room-test
    (let ((changed nil) (got nil))
      (let ((neoment-client-room-changed-functions (list (lambda (id) (push id changed)))))
        ;; Success records the list.
        (neoment-room-test-with-api (lambda (_) '(:ok ((pinned "$a" "$b"))))
          (neoment-room--fetch-pinned "!r:s" (lambda (p e) (setq got (list p e))))
          (should (equal (caar requests) neoment-room-test-pinned-path)))
        (should (equal got '(("$a" "$b") nil)))
        (should (equal (neoment-room-pinned-events room) '("$a" "$b")))
        (should (equal changed '("!r:s")))
        ;; Another error records nothing and passes the error on.
        (neoment-room-test-with-api (lambda (_) '(:error (:status 500 :error "boom")))
          (neoment-room--fetch-pinned "!r:s" (lambda (p e) (setq got (list p e)))))
        (should (equal got '(nil (:status 500 :error "boom"))))
        (should (equal (neoment-room-pinned-events room) '("$a" "$b")))
        ;; 404 means none.
        (neoment-room-test-with-api (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND")))
          (neoment-room--fetch-pinned "!r:s" (lambda (p e) (setq got (list p e)))))
        (should (equal got '(nil nil)))
        (should-not (neoment-room-pinned-events room))
        (should (equal changed '("!r:s" "!r:s")))))))

(ert-deftest neoment-room-goto-pinned-branches ()
  ;; Unavailable.
  (neoment-room-test
    (neoment-room-test-pin-history nil
      (neoment-room--goto-pinned "!r:s" "$x" :unavailable)
      (should (neoment-test-message-p "The pinned message is not available"))))
  ;; Loaded: point moves, the mark is pushed.
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$b" "@bob:s" "later" (neoment-room-test-ts 9 5 0))
    (neoment-room-test-pin-history nil
      (goto-char (point-max))
      (let ((from (point)))
        (neoment-room--goto-pinned "!r:s" "$a" (neoment-room-get-message room "$a"))
        (should (equal (get-text-property (point) 'neoment-message) "$a"))
        (should (= (mark t) from))
        (should (neoment-test-message-p "Found pinned message")))))
  ;; Not loaded: one context request, no question.
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "later" (neoment-room-test-ts 9 5 0))
    (let ((old (neoment-message--create :id "$old" :sender "@alice:s" :content "old"
                                        :timestamp (neoment-room-test-ts 8 0 0))))
      (neoment-room-test-window
          (list (neoment-room-test-context
                 (neoment-room-test-page-msg "$old" (neoment-room-test-ts 8 0 0))))
          nil
        (neoment-room--goto-pinned "!r:s" "$old" old)
        (should-not questions)
        (should (= (length (neoment-test-requests-to "/context/")) 1))
        (should-not (neoment-test-requests-to "/messages"))
        (should (equal (get-text-property (point) 'neoment-message) "$old"))
        (should (neoment-test-message-p "Found pinned message")))))
  ;; No longer visible: nothing moves.
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "later" (neoment-room-test-ts 9 5 0))
    (neoment-room-test-window
        (list '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Not allowed")))
        nil
      (let ((from (point)))
        (neoment-room--goto-pinned
         "!r:s" "$old" (neoment-message--create :id "$old" :sender "@alice:s"
                                                :timestamp (neoment-room-test-ts 8 0 0)))
        (should (= (point) from))
        (should-not (neoment-room-detached room))
        (should (neoment-test-message-p
                 "The message could not be found or you cannot see it")))))
  ;; From a thread buffer: the room buffer is selected.
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-thread-messages room)
    (neoment-room-test-pin-history nil
      (neoment-room-test-thread
        (neoment-room--goto-pinned "!r:s" "$a" (neoment-room-get-message room "$a"))
        (should (eq (window-buffer (selected-window)) (neoment-room--find-buffer "!r:s")))
        (should (equal (get-text-property (point) 'neoment-message) "$a")))))
  ;; A thread reply opens its thread buffer.
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-pin-history nil
      (let ((opened nil))
        (cl-letf (((symbol-function 'neoment-room-open-thread-buffer)
                   (lambda (room-id root &rest _) (push (list room-id root) opened))))
          (neoment-room--goto-pinned "!r:s" "$r1" (neoment-room-get-message room "$r1")))
        (should (equal opened '(("!r:s" "$root"))))))))

(ert-deftest neoment-room-pin-notice-keeps-reaction-keymap ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hello" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$n1" "@bob:s" "Bob pinned a message"
                           (neoment-room-test-ts 9 1 0) :is-state t :pinned-id "$a"
                           :reactions '(("👍" ("$re" . "@me:s"))))
    (let ((buffer (neoment-room-test-buffer))
          (called nil))
      (unwind-protect
          (with-current-buffer buffer
            (cl-letf (((symbol-function 'neoment-room--goto-pinned)
                       (lambda (_room-id id _message) (push id called))))
              (goto-char (point-min))
              (let ((match (text-property-search-forward 'neoment-reaction)))
                (should match)
                ;; The bubble keeps its keymap, on its first character too.
                (goto-char (prop-match-beginning match))
                (should (eq (key-binding (kbd "RET")) #'neoment-room-toggle-reaction-at-point))
                (should-not (get-text-property (point) 'neoment-pinned-id))
                (goto-char (1- (prop-match-end match)))
                (should (eq (key-binding (kbd "RET")) #'neoment-room-toggle-reaction-at-point)))
              ;; RET on the body still jumps.
              (call-interactively (neoment-room-test-key-at "Bob pinned"))
              (should (equal called '("$a")))))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-goto-pinned-thread-reply ()
  ;; Root loaded but the reply not shown in the thread: a clear message.
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-pin-history nil
      (cl-letf (((symbol-function 'neoment-room-open-thread-buffer) #'ignore))
        (neoment-room--goto-pinned
         "!r:s" "$r9" (neoment-message--create :id "$r9" :sender "@bob:s"
                                               :thread-root-id "$root"
                                               :timestamp (neoment-room-test-ts 9 3 0))))
      (should (neoment-test-message-p "The pinned message was not found in its thread"))))
  ;; Root loaded: the thread buffer opens on the reply.
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-pin-history nil
      (unwind-protect
          (progn
            (neoment-room--goto-pinned "!r:s" "$r2" (neoment-room-get-message room "$r2"))
            (should (eq (current-buffer) (neoment-room--find-buffer "!r:s" "$root")))
            (should (equal (get-text-property (point) 'neoment-message) "$r2"))
            (should (neoment-test-message-p "Found pinned message")))
        (when-let* ((thread (neoment-room--find-buffer "!r:s" "$root")))
          (kill-buffer thread))))))

(ert-deftest neoment-room-goto-pinned-reply-root-not-loaded ()
  (let ((reply (lambda ()
                 (neoment-message--create :id "$r" :sender "@bob:s" :content "reply"
                                          :thread-root-id "$root"
                                          :timestamp (neoment-room-test-ts 11 30 0))))
        (root-event `(:ok ((type . "m.room.message") (event_id . "$root")
                           (sender . "@alice:s")
                           (origin_server_ts . ,(neoment-room-test-ts 9 0 0))
                           (content . ((msgtype . "m.text") (body . "root")))))))
    ;; The root is fetched, then the thread opens on the reply at once,
    ;; with no room history and no question.
    (neoment-room-test
      (neoment-room-test-msg room "$new" "@alice:s" "new" (neoment-room-test-ts 12 0 0))
      (neoment-room-test-window nil nil
        (let ((opened nil))
          (cl-letf* ((http (symbol-function 'neoment-http-request))
                     ((symbol-function 'neoment-http-request)
                      (lambda (&rest args)
                        (if (string-search "/event/" (plist-get args :url))
                            (progn (push (plist-get args :url) opened)
                                   (funcall (plist-get args :callback) root-event))
                          (apply http args))))
                     ((symbol-function 'neoment-room--goto-thread-reply)
                      (lambda (room-id root-id id &optional _what)
                        (push (list room-id root-id id) opened))))
            (neoment-room--goto-pinned "!r:s" "$r" (funcall reply))
            (should-not questions)
            (should-not (neoment-test-requests-to "/messages"))
            (should-not (neoment-test-requests-to "/context/"))
            (should (equal (car opened) '("!r:s" "$root" "$r")))
            (should (string-search "/event/%24root" (cadr opened)))
            (should-not (neoment-test-message-p
                         "The pinned message was not found in the room timeline"))))))
    ;; The root cannot be fetched.
    (neoment-room-test
      (neoment-room-test-msg room "$new" "@alice:s" "new" (neoment-room-test-ts 12 0 0))
      (neoment-room-test-window nil nil
        (cl-letf* ((http (symbol-function 'neoment-http-request))
                   ((symbol-function 'neoment-http-request)
                    (lambda (&rest args)
                      (if (string-search "/event/" (plist-get args :url))
                          (funcall (plist-get args :callback)
                                   '(:error (:status 404 :errcode "M_NOT_FOUND")))
                        (apply http args))))
                   ((symbol-function 'neoment-room-open-thread-buffer)
                    (lambda (&rest _) (error "Should not open the thread"))))
          (neoment-room--goto-pinned "!r:s" "$r" (funcall reply))
          (should-not (neoment-test-requests-to "/messages"))
          (should-not questions)
          (should (neoment-test-message-p
                   "The thread of the pinned message is not available")))))))

(ert-deftest neoment-room-goto-pinned-waits-for-new-room-buffer ()
  ;; From a thread buffer of a room with no room history loaded yet: the
  ;; room buffer is opened and the search waits for its first history
  ;; page.
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "later" (neoment-room-test-ts 9 5 0))
    (neoment-room-test-thread-messages room)
    (let ((page-callbacks nil)
          (questions nil)
          (old (neoment-message--create :id "$old" :sender "@alice:s" :content "old"
                                        :timestamp (neoment-room-test-ts 8 0 0))))
      (neoment-test-with-http
          (lambda (args)
            (when (string-search "/messages" (plist-get args :url))
              (push (plist-get args :callback) page-callbacks))
            'pending)
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t))
                  ((symbol-function 'neoment-rooms-schedule-refresh) #'ignore))
          (neoment-room-test-thread
            (unwind-protect
                (progn
                  (neoment-room--goto-pinned "!r:s" "$old" old)
                  (should (neoment-room--find-buffer "!r:s"))
                  ;; Nothing searched or asked yet, one history request.
                  (should (= (length page-callbacks) 1))
                  (should-not questions)
                  (should-not (neoment-test-message-p "Found pinned message"))
                  (funcall (car page-callbacks)
                           (neoment-room-test-page
                            "t1" (neoment-room-test-page-msg "$old" (neoment-room-test-ts 8 0 0))))
                  (should (= (length page-callbacks) 1))
                  (should-not questions)
                  (should (eq (current-buffer) (neoment-room--find-buffer "!r:s")))
                  (should (equal (get-text-property (point) 'neoment-message) "$old"))
                  (should (neoment-test-message-p "Found pinned message")))
              (when-let* ((main (neoment-room--find-buffer "!r:s")))
                (kill-buffer main)))))))))

(ert-deftest neoment-room-goto-pinned-reopened-room-buffer ()
  ;; From a thread buffer whose room buffer was killed (issue #329): the
  ;; room buffer shows the kept messages at once, so the jump loads the
  ;; window of the message right away, with no question.
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "later" (neoment-room-test-ts 9 5 0))
    (neoment-room-test-thread-messages room)
    (setf (neoment-room-prev-batch room) "t0")
    (let ((questions nil)
          (old (neoment-message--create :id "$old" :sender "@alice:s" :content "old"
                                        :timestamp (neoment-room-test-ts 8 0 0))))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t))
                ((symbol-function 'neoment-rooms-schedule-refresh) #'ignore))
        (neoment-room-test-thread
          (unwind-protect
              (progn
                (neoment-room--goto-pinned "!r:s" "$old" old)
                (should-not questions)
                (should-not (neoment-test-requests-to "/messages"))
                (let ((requests (neoment-test-requests-to "/context/")))
                  (should (= (length requests) 1))
                  (funcall (plist-get (car requests) :callback)
                           (neoment-room-test-context
                            (neoment-room-test-page-msg "$old" (neoment-room-test-ts 8 0 0)))))
                (should (eq (current-buffer) (neoment-room--find-buffer "!r:s")))
                (should (equal (get-text-property (point) 'neoment-message) "$old"))
                (should (neoment-test-message-p "Found pinned message")))
            (when-let* ((main (neoment-room--find-buffer "!r:s")))
              (kill-buffer main))))))))

;;;; Local echoes (issue #328)

(defun neoment-room-test-echo-lines (&optional thread)
  "Return the rendered lines of !r:s (THREAD), without the margin and dates."
  (seq-remove (lambda (line) (string-search "──" line))
              (split-string (neoment-room-test-plain "!r:s" thread) "\n")))

(defun neoment-room-test-fail (index)
  "Make the send request number INDEX fail."
  (neoment-test-answer-send index '(:error (:status nil :error "Network error"))))

(ert-deftest neoment-room-echo-position ()
  (neoment-room-test
    ;; The local clock is behind the server's.
    (neoment-room-test-msg room "$b" "@bob:s" "from bob" (+ (neoment--now-ms) 86400000))
    (let ((one (neoment-test-send "one"))
          (two (neoment-test-send "two")))
      (should (equal (neoment-room-test-echo-lines)
                     '(" from bob" " one (sending...)" " two (sending...)")))
      (neoment-test-answer-send 1 '(:ok ((event_id . "$2"))))
      (should (equal (neoment-room-test-echo-lines)
                     '(" from bob" " one (sending...)" " two")))
      ;; Received while it is sent.
      (neoment-room-test-msg room "$c" "@carol:s" "from carol" (+ (neoment--now-ms) 86400001))
      (neoment-events-handle room (neoment-test-echo-event two "$2" :ts 1000))
      (should (equal (neoment-room-test-echo-lines)
                     '(" two" " from bob" " from carol" " one (sending...)")))
      (neoment-events-handle room (neoment-test-echo-event one "$1" :ts 900))
      (should (equal (neoment-room-test-echo-lines)
                     '(" one" " two" " from bob" " from carol"))))))

(ert-deftest neoment-room-echo-in-empty-room ()
  (neoment-room-test
    (neoment-test-send "first")
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (= (length lines) 2))
      (should (equal (car lines) (substring-no-properties
                                  (neoment-room--date-separator (neoment--now-ms)))))
      (should (string-suffix-p " Me first (sending...)" (nth 1 lines))))))

(ert-deftest neoment-room-echo-states ()
  (neoment-room-test
    (let ((echo (neoment-test-send "hello **you**\nmore")))
      (should (equal (neoment-room-test-echo-lines)
                     '(" hello **you**" "more (sending...)")))
      ;; Dimmed on every line.
      (let ((text (neoment-room-render "!r:s")))
        (dolist (word '("hello" "you" "more" "(sending"))
          (should (memq 'neoment-comment
                        (ensure-list (get-text-property (string-search word text)
                                                        'face text))))))
      (neoment-room-test-fail 0)
      (should (equal (neoment-room-test-echo-lines)
                     '(" hello **you**" "more"
                       "Not sent: Network error. Press y to send again or k to discard.")))
      (let* ((text (neoment-room-render "!r:s"))
             (pos (string-search "Not sent" text)))
        (should (eq (get-text-property pos 'face text) 'neoment-send-error))
        (should (equal (get-text-property pos 'neoment-message text)
                       (neoment-echo-txn-id echo)))
        (should-not (memq 'neoment-comment
                          (ensure-list (get-text-property (string-search "hello" text)
                                                          'face text)))))
      ;; Confirmed: no mark.
      (neoment-compose-send-echo echo)
      (neoment-test-answer-send 1 '(:ok ((event_id . "$1"))))
      (let ((sent (neoment-room-render "!r:s"))
            (id (neoment-echo-txn-id echo)))
        (setf (neoment-message-timestamp (neoment-echo-message echo)) 1000)
        (setq sent (neoment-room-render "!r:s"))
        (neoment-events-handle room (neoment-test-echo-event echo "$1" :ts 1000))
        (should (equal (substring-no-properties sent)
                       (neoment-room-test-plain "!r:s")))
        (should-not (string-search id (format "%S" (neoment-room-render "!r:s"))))))))

(ert-deftest neoment-room-echo-reply-and-attachment ()
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "question" 1000)
    (neoment-test-send "**yes** @bob:s" :reply-to "$b" :reply-sender "@bob:s")
    (neoment-test-send "look" :attachment '(:filename "a.png" :url "mxc://s/a"
                                                       :mimetype "image/png"))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (string-search "┃ Bob:\n┃ question\n**yes** " text))
      (should (string-search "Image: a.png" text))
      (should (string-search "look (sending...)" text)))))

(ert-deftest neoment-room-echo-rebound-key ()
  (neoment-room-test
    (neoment-test-send "hello")
    (neoment-room-test-fail 0)
    (let ((neoment-room-mode-map (copy-keymap neoment-room-mode-map)))
      (keymap-unset neoment-room-mode-map "y" t)
      (keymap-set neoment-room-mode-map "Y" #'neoment-room-send-again)
      (should (string-search "Press Y to send again" (neoment-room-test-plain "!r:s"))))))

(ert-deftest neoment-room-echo-no-marker-or-receipts ()
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "from bob" 1000)
    (setf (neoment-room-fully-read room) "$b")
    (neoment-events-handle
     room (neoment-test-event
           "m.receipt" :content '(($b . ((m.read . ((@alice:s . ((ts . 9999999999999))))))))))
    (neoment-test-send "hello")
    (let ((lines (neoment-room-test-echo-lines)))
      (should (= (length lines) 3))
      (should (equal (car lines) " from bob"))
      (should (string-search "Read by Alice" (nth 1 lines)))
      (should (equal (nth 2 lines) " hello (sending...)")))
    ;; A message from Bob still gets the marker, above the echo.
    (neoment-room-test-msg room "$b2" "@bob:s" "again" 2000)
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (< (string-search "from bob" text)
                 (string-search (substring-no-properties (neoment-room--unread-marker)) text)
                 (string-search "again" text)
                 (string-search "hello" text))))))

(ert-deftest neoment-room-echo-not-in-other-rooms ()
  (neoment-room-test
    (neoment-get-room "!b:s")
    (neoment-test-send "hello")
    (should-not (string-search "hello" (neoment-room-render "!b:s")))))

(ert-deftest neoment-room-echo-thread ()
  (neoment-room-test
    (setq neoment-client-room-changed-functions (list #'neoment-room-refresh))
    (neoment-room-test-msg room "$a" "@alice:s" "root" 1000)
    (neoment-room-test-selected
      (delete-other-windows)
      (neoment-room-render-buffer)
      (neoment-test-send "in it" :thread-root-id "$a")
      (neoment-ui-flush)
      (should (string-search "in it (in thread) (sending...)" (buffer-string)))
      (neoment-room-test-fail 0)
      (neoment-ui-flush)
      (should (string-search "in it (in thread)\nNot sent: Network error." (buffer-string)))
      ;; Opening the thread moves the echo there; killing it moves it back.
      (let ((thread (neoment-room-open-thread-buffer "!r:s" "$a")))
        (neoment-ui-flush)
        (with-current-buffer thread
          (should (string-search "in it\nNot sent" (buffer-string))))
        (with-current-buffer buffer
          (should-not (string-search "in it" (buffer-string))))
        (kill-buffer thread)
        (neoment-ui-flush)
        (with-current-buffer buffer
          (should (string-search "in it (in thread)" (buffer-string)))
          ;; `y' sends it to the thread.
          (goto-char (point-min))
          (search-forward "in it")
          (neoment-room-send-again)
          (should (equal (neoment-json-get
                          (plist-get (nth 1 (neoment-test-requests-to "/send/")) :json)
                          'm.relates_to 'event_id)
                         "$a"))))
      ;; Other threads do not show it.
      (should-not (string-search "in it" (neoment-room-render "!r:s" "$other"))))))

(ert-deftest neoment-room-echo-replaced-keeps-cursor ()
  (dolist (answer-first '(t nil))
    (neoment-room-test
      (neoment-room-test-msg room "$a" "@alice:s" "first" 1000)
      (neoment-room-test-selected
        (let ((echo (neoment-test-send "hello\nthere"))
              (w (selected-window)))
          (neoment-room-render-buffer)
          (goto-char (point-min))
          (search-forward "he")
          (set-window-point w (point))
          (set-window-start w (line-beginning-position) t)
          ;; Bob's message was received after it was sent.
          (neoment-room-test-msg room "$b" "@bob:s" "from bob" 3000)
          (when answer-first
            (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
            (neoment-room-render-buffer)
            (should (looking-at-p "llo\nthere")))
          (neoment-events-handle
           room (neoment-test-echo-event echo "$1" :ts 2000 :no-txn answer-first))
          (neoment-room-render-buffer)
          (should (looking-at-p "llo\nthere\n"))
          (should (equal (get-text-property (point) 'neoment-message) "$1"))
          (should (string-search " from bob" (buffer-substring (point) (point-max))))
          (should (= (window-point w) (point)))
          (should (= (window-start w) (line-beginning-position))))))))

(ert-deftest neoment-room-echo-keeps-cursor-elsewhere ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first message" 1000)
    (neoment-room-test-selected
      (neoment-room-render-buffer)
      (goto-char (point-max))
      (search-backward "message")
      (let ((point (point)) (start (window-start)) (echo nil))
        (dolist (step (list (lambda () (setq echo (neoment-test-send "hello")))
                            (lambda () (neoment-room-test-fail 0))
                            (lambda () (neoment-events-handle
                                        room (neoment-test-echo-event echo "$1" :ts 2000)))))
          (funcall step)
          (neoment-room-render-buffer)
          (should (= (point) point))
          (should (= (window-start) start)))))))

(ert-deftest neoment-room-echo-cursor-at-end-of-buffer ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "first" 1000)
    (neoment-room-test-selected
      (let ((one (neoment-test-send "one"))
            (two (neoment-test-send "two"))
            (w (selected-window))
            (ts 2000))
        (cl-flet ((render-after-message ()
                    (neoment-room-test-msg room (format "$b%d" ts) "@bob:s" "x\ny" (cl-incf ts))
                    (neoment-room-render-buffer)
                    (should (= (window-point w) (point)))
                    (should (eolp))))
          (neoment-room-render-buffer)
          (goto-char (point-max))
          (set-window-point w (point))
          (render-after-message)
          (should (eq (neoment-room--echo-at-point) two))
          ;; It fails: still at the end, now on the reason line.
          (neoment-room-test-fail 0)
          (neoment-room-test-fail 1)
          (render-after-message)
          (should (eobp))
          (should (eq (neoment-room--echo-at-point) two))
          ;; Its event replaces it above the other failed echo.
          (neoment-events-handle room (neoment-test-echo-event two "$2" :ts 9000))
          (render-after-message)
          (should (equal (get-text-property (line-beginning-position) 'neoment-message)
                         "$2"))
          (should-not (eobp))
          ;; The last echo is replaced too.
          (goto-char (point-max))
          (set-window-point w (point))
          (should (eq (neoment-room--echo-at-point) one))
          (neoment-events-handle room (neoment-test-echo-event one "$1" :ts 9001))
          (render-after-message)
          (should (eobp))
          (should (equal (get-text-property (line-beginning-position) 'neoment-message)
                         "$1")))))))

(ert-deftest neoment-room-echo-gone-keeps-line ()
  (dolist (gone '(replaced discarded thread-opened))
    (neoment-room-test
      (neoment-room-test-msg room "$a" "@alice:s" "root" 1000)
      (neoment-room-test-msg room "$b" "@bob:s" "from bob" 2000)
      (neoment-room-test-selected
        (let ((echo (neoment-test-send "in it" :thread-root-id "$a"))
              (w (selected-window)))
          (neoment-room-test-fail 0)
          (neoment-test-send "after")
          (neoment-room-render-buffer)
          (goto-char (point-min))
          (search-forward "in ")
          (set-window-point w (point))
          (set-window-start w (line-beginning-position) t)
          (let ((line (line-number-at-pos)))
            (cl-letf* ((find (symbol-function 'neoment-room--find-buffer))
                       ((symbol-function 'neoment-room--find-buffer)
                        (lambda (room-id &optional root-id)
                          (or (and root-id (eq gone 'thread-opened) buffer)
                              (funcall find room-id root-id)))))
              (pcase gone
                ('replaced
                 (neoment-events-handle room (neoment-test-echo-event echo "$1" :ts 4000)))
                ('discarded (neoment-room-discard-unsent)))
              (neoment-room-render-buffer)
              (should-not (string-search "in it" (buffer-string)))
              (should (= (line-number-at-pos) line))
              (should (= (window-point w) (point)))
              (should (= (window-start w) (line-beginning-position)))
              ;; Nothing is left on the line of the last echo.
              (neoment-room-test-fail 1)
              (neoment-room-render-buffer)
              (goto-char (point-max))
              (set-window-point w (point))
              (set-window-start w (line-beginning-position) t)
              (neoment-room-discard-unsent)
              (neoment-room-render-buffer)
              (should (string-search "from bob" (thing-at-point 'line)))
              (should (= (window-start w) (line-beginning-position)))
              (should (< (window-start w) (point-max))))))))))

(ert-deftest neoment-room-echo-reason-period ()
  (neoment-room-test
    (neoment-test-send "hello")
    (neoment-test-answer-send 0 '(:error (:status nil :error "Too large.")))
    (should (string-search "\nNot sent: Too large. Press y"
                           (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-gap-below-keeps-lines-under-timeline ()
  (dolist (case (list (list "Typing: " (lambda (room)
                                        (setf (neoment-room-typing room) '("@bob:s"))))
                      (list "Moved" (lambda (room)
                                      (setf (neoment-room-tombstone room)
                                            '(:body "Moved" :replacement-room "!new:s"))))
                      (list "New room: " (lambda (room)
                                           (setf (neoment-room-tombstone room)
                                                 '(:body "Moved" :replacement-room "!new:s"))))
                      (list "You do not have permission"
                            (lambda (room)
                              (setf (neoment-room-power-levels room)
                                    (neoment-power-levels-from-content
                                     '((events_default . 50))))))))
    (neoment-room-test
      (neoment-room-test-msg room "$1" "@alice:s" "one" (neoment-room-test-ts 8 0 0))
      (funcall (cadr case) room)
      (let ((buffer (neoment-room-test-buffer)))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-room-test-goto (car case))
              (forward-char 2)
              (cl-flet ((check ()
                          (neoment-room-render-buffer)
                          (should (looking-at (regexp-quote (substring (car case) 2))))))
                ;; A line below the last message appears, a page is loaded
                ;; below it, and it goes.
                (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0)
                                                  :state 'loading)))
                  (check)
                  (neoment-room-test-msg room "$3" "@bob:s" "three\nlines"
                                         (neoment-room-test-ts 8 40 0))
                  (setf (neoment-gap-ts gap) (neoment-room-test-ts 8 40 0))
                  (check)
                  (setf (neoment-gap-ts gap) (neoment-room-test-ts 9 0 0))
                  (check))
                (setf (neoment-room-gaps room) nil)
                (neoment-room-test-msg room "$2" "@bob:s" "two" (neoment-room-test-ts 8 30 0))
                (check)))
          (kill-buffer buffer))))))

;;;; Local echoes and missing messages

(ert-deftest neoment-room-gap-line-and-echoes ()
  (neoment-room-test
    (neoment-test-send "one")
    (neoment-test-send "two")
    ;; Only echoes, whatever the clocks say.
    (let ((gap (neoment-room-test-gap room (+ (neoment--now-ms) 86400000))))
      (should (equal (neoment-room-test-echo-lines)
                     (list neoment-room-test-gap-text " one (sending...)" " two (sending...)")))
      ;; After the last received message.
      (neoment-room-test-msg room "$b" "@bob:s" "from bob" (neoment-room-test-ts 9 0 0))
      (should (equal (neoment-room-test-echo-lines)
                     (list " from bob" neoment-room-test-gap-text
                           " one (sending...)" " two (sending...)")))
      ;; Before it.
      (setf (neoment-gap-ts gap) (neoment-room-test-ts 9 0 0))
      (should (equal (neoment-room-test-echo-lines)
                     (list neoment-room-test-gap-text " from bob"
                           " one (sending...)" " two (sending...)"))))))

(ert-deftest neoment-room-gap-line-and-echo-keys ()
  (neoment-room-test
    (neoment-test-send "one")
    (neoment-room-test-fail 0)
    (setf (neoment-room-prev-batch room) "h1")
    (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0)))
          (buffer (neoment-room-test-buffer))
          (composed 0))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer buffer)
            (cl-letf (((symbol-function 'neoment-room-compose)
                       (lambda () (interactive) (cl-incf composed))))
              ;; `y' and `k' do nothing to the echo below the line.
              (neoment-room-test-goto "missing here")
              (dolist (key '("y" "k"))
                (setq neoment-test--messages nil)
                (call-interactively (key-binding (kbd key)))
                (should (neoment-test-message-p "No unsent message under the cursor")))
              ;; RET on the echo and its failure does not load the gap.
              (dolist (text '("one" "Not sent"))
                (neoment-room-test-goto text)
                (neoment-room-test-ret))
              (should (= 2 composed))
              (should (eq (neoment-gap-state gap) 'stopped))
              (neoment-room-test-goto "missing here")
              (neoment-room-test-ret)
              (should (eq (neoment-gap-state gap) 'loading))
              ;; The echo has its own keys.
              (neoment-room-test-goto "Not sent")
              (call-interactively (key-binding (kbd "y")))
              (should (= 2 (length (neoment-test-requests-to "/send/"))))))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-gap-filled-keeps-cursor-on-echo-and-below ()
  (neoment-room-test
    (neoment-room-test-msg room "$9" "@bob:s" "from bob" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-typing room) '("@bob:s"))
    (let ((gap (neoment-room-test-gap room (neoment-room-test-ts 9 0 0)))
          (echo (neoment-test-send "one"))
          (failed (neoment-test-send "two"))
          (buffer (neoment-room-test-buffer)))
      (neoment-room-test-fail 1)
      (unwind-protect
          (with-current-buffer buffer
            (neoment-room-render-buffer)
            ;; The event of the first echo comes with the gap, and moves
            ;; above Bob's message.
            (neoment-room-test-goto "Typing: ")
            (forward-char 3)
            (neoment-events-handle
             room (neoment-test-echo-event echo "$3" :ts (neoment-room-test-ts 8 0 0)) t)
            (setf (neoment-room-gaps room) (remq gap (neoment-room-gaps room)))
            (neoment-room-render-buffer)
            (should (looking-at "ing: Bob"))
            ;; Also when the last echo is replaced.
            (neoment-events-handle
             room (neoment-test-echo-event failed "$4" :ts (neoment-room-test-ts 8 1 0)) t)
            (neoment-room-render-buffer)
            (should (looking-at "ing: Bob"))
            ;; At the end of the buffer, the cursor follows the echo.
            (setf (neoment-room-typing room) nil)
            (let ((last (neoment-test-send "three")))
              (neoment-room-render-buffer)
              (goto-char (point-max))
              (neoment-room-test-msg room "$5" "@bob:s" "skipped" (neoment-room-test-ts 8 2 0))
              (neoment-room-render-buffer)
              (should (eobp))
              (neoment-events-handle
               room (neoment-test-echo-event last "$6" :ts (neoment-room-test-ts 8 3 0)) t)
              (neoment-room-render-buffer)
              (should (looking-back "three" (line-beginning-position)))
              (should (eolp))
              (should-not (eobp))))
        (kill-buffer buffer)))))

;;;; Ignored users

(ert-deftest neoment-room-ignored-messages-hidden ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "from alice" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$b" "@bob:s" "from bob" (neoment-room-test-ts 9 1 0))
    (neoment-room-test-msg room "$n" "@bob:s" "Bob changed the room name to New"
                           (neoment-room-test-ts 9 2 0) :is-state t)
    (neoment-client-set-ignored-users '("@bob:s"))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (string-search "from alice" text))
      (should-not (string-search "from bob" text))
      (should-not (string-search "room name" text)))
    ;; Unignoring shows the held messages again, without a fetch.
    (neoment-client-set-ignored-users nil)
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (string-search "from bob" text))
      (should (string-search "room name" text)))
    (should-not neoment-test--requests)))

(ert-deftest neoment-room-ignored-thread-reply-hidden ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (neoment-room-test-msg room "$r3" "@carol:s" "carol reply" (neoment-room-test-ts 9 3 0)
                           :thread-root-id "$root")
    (neoment-client-set-ignored-users '("@bob:s"))
    (let ((text (neoment-room-test-plain "!r:s" "$root")))
      (should (string-search "root" text))
      (should (string-search "carol reply" text))
      (should-not (string-search "first reply" text)))
    (neoment-client-set-ignored-users nil)
    (should (string-search "first reply" (neoment-room-test-plain "!r:s" "$root")))))

(ert-deftest neoment-room-ignored-state-still-applies ()
  (neoment-room-test
    (neoment-client-set-ignored-users '("@bob:s"))
    (neoment-events-handle room (neoment-test-event "m.room.name" :id "$n" :sender "@bob:s"
                                                    :state-key "" :content '((name . "New"))))
    (should (equal (neoment-room-display-name "!r:s") "New"))
    (should-not (string-search "New" (neoment-room-test-plain "!r:s")))))

(ert-deftest neoment-room-ignored-reactions-hidden ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0)
                           :reactions '(("👍" ("$r1" . "@alice:s") ("$r2" . "@bob:s"))
                                        ("🎉" ("$r3" . "@bob:s"))))
    (neoment-client-set-ignored-users '("@bob:s"))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (member (neoment-room-test-bubble "👍") lines))
      (should-not (seq-find (lambda (l) (string-search "🎉" l)) lines)))))

(ert-deftest neoment-room-ignored-receipts-hidden ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-receipt room "@bob:s" "$a" 1)
    (neoment-room-test-receipt room "@carol:s" "$a" 2)
    (let ((neoment-show-read-receipts t))
      (neoment-client-set-ignored-users '("@bob:s"))
      (should (equal (neoment-room-test-receipt-lines "!r:s") '("Read by Carol")))
      (should-not (neoment-room-test-reader-of "!r:s" "@bob:s"))
      (should (equal (neoment-room-test-reader-of "!r:s" "@carol:s") "hi")))))

(ert-deftest neoment-room-ignored-reply-quote ()
  (neoment-room-test
    (let ((bob (neoment-room-test-msg room "$b" "@bob:s" "secret text"
                                      (neoment-room-test-ts 9 0 0))))
      (neoment-room-test-msg room "$a" "@alice:s" "answer" (neoment-room-test-ts 9 1 0)
                             :replying-to (copy-neoment-message bob)))
    (neoment-client-set-ignored-users '("@bob:s"))
    (let ((lines (neoment-room-test-displayed "!r:s")))
      (should (seq-find (lambda (l) (string-search "answer" l)) lines))
      (should (seq-find (lambda (l) (string-suffix-p "┃ Message from an ignored user" l))
                        lines))
      (should-not (seq-find (lambda (l) (string-search "secret" l)) lines))
      (should-not (seq-find (lambda (l) (string-search "Bob:" l)) lines)))))

(ert-deftest neoment-room-ignored-change-schedules-render ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0))
    (let ((buffer (neoment-room-test-buffer))
          scheduled)
      (unwind-protect
          (cl-letf (((symbol-function 'neoment-ui-schedule)
                     (lambda (b f) (push (cons b f) scheduled))))
            (neoment-client-set-ignored-users '("@bob:s"))
            (should (member (cons buffer #'neoment-room-render-buffer) scheduled))
            ;; The same set again schedules nothing.
            (setq scheduled nil)
            (neoment-client-set-ignored-users '("@bob:s"))
            (should-not scheduled))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-ignored-typing-hidden ()
  (neoment-room-test
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 0 0))
    (setf (neoment-room-typing room) '("@alice:s" "@bob:s" "@me:s"))
    (neoment-client-set-ignored-users '("@bob:s"))
    (should (equal (car (last (neoment-room-test-displayed "!r:s"))) "Typing: Alice"))
    ;; Only ignored users typing: no line.
    (setf (neoment-room-typing room) '("@bob:s"))
    (should-not (seq-find (lambda (l) (string-prefix-p "Typing:" l))
                          (neoment-room-test-displayed "!r:s")))))

(ert-deftest neoment-room-goto-pinned-ignored-sender ()
  (neoment-room-test
    (neoment-room-test-msg room "$b" "@bob:s" "later" (neoment-room-test-ts 9 5 0))
    (neoment-client-set-ignored-users '("@alice:s"))
    (let ((old (neoment-message--create :id "$old" :sender "@alice:s" :content "old"
                                        :timestamp (neoment-room-test-ts 8 0 0))))
      (neoment-room-test-pin-history
          (list (neoment-room-test-page "t1" (neoment-room-test-page-msg "$old" (neoment-room-test-ts 8 0 0))))
        (let ((from (point)))
          (neoment-room--goto-pinned "!r:s" "$old" old)
          (should-not questions)
          (should (= served 0))
          (should (= (point) from))
          (should (neoment-test-message-p "The pinned message is from an ignored user")))))))

;;;; Jump to date

(ert-deftest neoment-room-fetch-history-limit ()
  (neoment-room-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-room--fetch-history room nil)
    (should (equal (alist-get 'limit (plist-get (car (last neoment-test--requests)) :query))
                   "20"))
    (neoment-room--fetch-history room nil nil 100)
    (should (equal (alist-get 'limit (plist-get (car (last neoment-test--requests)) :query))
                   "100"))))

(ert-deftest neoment-room-jump-date-helpers ()
  (let ((neoment-room-time-zone "UTC0"))
    (should (equal (neoment-room--jump-date "2026-11-03") '("2026-11-03" . 1793664000000)))
    ;; A time in the input is ignored.
    (should (equal (neoment-room--jump-date "2026-11-03 15:30")
                   '("2026-11-03" . 1793664000000)))
    (let ((now (encode-time (list 0 30 18 24 12 2026 nil nil 0))))
      (cl-letf (((symbol-function 'current-time) (lambda () now)))
        (should (neoment-room--future-date-p (cdr (neoment-room--jump-date "2026-12-25"))))
        (should-not (neoment-room--future-date-p (cdr (neoment-room--jump-date "2026-12-24"))))
        (should-not (neoment-room--future-date-p (cdr (neoment-room--jump-date "2026-11-03"))))))))

(defmacro neoment-room-test-jump (lookups pages &rest body)
  "Run BODY in the selected room buffer `buffer' of !r:s.
`timestamp_to_event' requests are answered by LOOKUPS and history
requests by PAGES, in order; a `pending' answer is kept unanswered.
`questions' collects the `y-or-n-p' questions."
  (declare (indent 2))
  `(let ((lookups ,lookups)
         (pages ,pages)
         (questions nil))
     (neoment-test-with-http
         (lambda (args)
           (let ((url (plist-get args :url)))
             (cond
              ((string-search "/timestamp_to_event" url)
               (or (pop lookups) (error "No more lookups")))
              ((string-search "/messages" url)
               (or (pop pages) (error "No more pages")))
              (t 'pending))))
       (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t)))
         (save-window-excursion
           (let ((buffer (neoment-room-test-buffer)))
             (unwind-protect
                 (progn (switch-to-buffer buffer)
                        (with-current-buffer buffer ,@body))
               (when (buffer-live-p buffer) (kill-buffer buffer)))))))))

(defun neoment-room-test-jump-lookups ()
  "Return the `timestamp_to_event' requests sent, oldest first."
  (neoment-test-requests-to "/timestamp_to_event"))

(defun neoment-room-test-jump-new (room)
  "Handle a message $new at 12:00 on 23 November in ROOM."
  (neoment-room-test-handle-msg room "$new" "new" (neoment-room-test-ts 12 0 0)))

(defun neoment-room-test-jump-around (room)
  "Handle messages $a at 09:58 and $b at 10:03 in ROOM, and a reaction $r at 10:00."
  (neoment-room-test-handle-msg room "$a" "before" (neoment-room-test-ts 9 58 0))
  (neoment-room-test-handle-msg room "$b" "after" (neoment-room-test-ts 10 3 0))
  (neoment-events-handle
   room (neoment-test-event "m.reaction" :id "$r" :ts (neoment-room-test-ts 10 0 0)
                            :sender "@bob:s"
                            :content '((m.relates_to . ((rel_type . "m.annotation")
                                                        (event_id . "$a")
                                                        (key . "+")))))))

(defun neoment-room-test-after-anchor-p ()
  "Return non-nil when point is on the first content character of a header."
  (and (= (point) (1+ (line-beginning-position)))
       (get-text-property (line-beginning-position) 'neoment-header)
       (get-text-property (line-beginning-position) 'neoment-decoration)
       (not (get-text-property (point) 'neoment-decoration))))

(ert-deftest neoment-room-goto-nearest-message ()
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-room-test-jump nil nil
      (should (gethash "$r" (neoment-room-events room)))
      ;; A reaction lands on the next shown message.
      (goto-char (point-max))
      (let ((from (point))
            (marks 0))
        (advice-add 'push-mark :before (lambda (&rest _) (cl-incf marks))
                    '((name . neoment-room-test-marks)))
        (unwind-protect
            (should (neoment-room--goto-nearest-message "$r" (neoment-room-test-ts 10 0 0)))
          (advice-remove 'push-mark 'neoment-room-test-marks))
        (should (equal (get-text-property (point) 'neoment-message) "$b"))
        (should (neoment-room-test-after-anchor-p))
        (should (= marks 1))
        (should (= (mark t) from)))
      ;; A shown event is reached directly.
      (should (neoment-room--goto-nearest-message "$a" (neoment-room-test-ts 9 58 0)))
      (should (equal (get-text-property (point) 'neoment-message) "$a"))
      (should (neoment-room-test-after-anchor-p))
      ;; A thread reply newer than every message lands on the last one.
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$t" :ts (neoment-room-test-ts 11 0 0)
                                :content '((msgtype . "m.text") (body . "in thread")
                                           (m.relates_to . ((rel_type . "m.thread")
                                                            (event_id . "$a"))))))
      (neoment-room-render-buffer)
      (should-not (string-search "in thread" (buffer-string)))
      (should (neoment-room--goto-nearest-message "$t" (neoment-room-test-ts 11 0 0)))
      (should (equal (get-text-property (point) 'neoment-message) "$b"))
      (should (neoment-room-test-after-anchor-p))))
  ;; No shown message: point stays.
  (neoment-room-test
    (neoment-room-test-jump nil nil
      (let ((from (point)))
        (should-not (neoment-room--goto-nearest-message "$x" 5))
        (should (= (point) from))))))

(defmacro neoment-room-test-jump-command (date &rest body)
  "Run BODY with `org-read-date' answering DATE and today 24 December 2026."
  (declare (indent 1))
  ;; `org' is loaded first, so that the command's `require' does not
  ;; redefine the stub.
  `(let ((now (progn (require 'org)
                     (encode-time (list 0 0 12 24 12 2026 nil nil 0)))))
     (cl-letf (((symbol-function 'org-read-date) (lambda (&rest _) ,date))
               ((symbol-function 'current-time) (lambda () now)))
       ,@body)))

(defconst neoment-room-test-not-found
  '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Unable to find event")))

(ert-deftest neoment-room-jump-to-date-loaded-event ()
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-room-test-jump
        (list `(:ok ((event_id . "$a") (origin_server_ts . ,(neoment-room-test-ts 9 58 0)))))
        nil
      (goto-char (point-max))
      (let ((from (point)))
        (neoment-room-test-jump-command "2026-11-23 15:30"
          (neoment-room-jump-to-date))
        (let ((req (car (neoment-room-test-jump-lookups))))
          (should (string-suffix-p "/_matrix/client/v1/rooms/%21r%3As/timestamp_to_event"
                                   (plist-get req :url)))
          (should (equal (plist-get req :query)
                         `((ts . ,(number-to-string (neoment-room-test-ts 0 0 0)))
                           (dir . "f")))))
        (should (= (length (neoment-room-test-jump-lookups)) 1))
        (should-not (neoment-test-requests-to "/messages"))
        (should (equal (get-text-property (point) 'neoment-message) "$a"))
        (should (neoment-room-test-after-anchor-p))
        (should (= (mark t) from))
        (should (equal neoment-test--messages
                       '("[Neoment] Looking up 2026-11-23..."
                         "[Neoment] Jumped to 2026-11-23")))))))

(ert-deftest neoment-room-jump-to-date-request-ts ()
  (neoment-room-test
    (setf (neoment-room-prev-batch room) "t0")
    (neoment-room-test-jump (list 'pending) nil
      (neoment-room-test-jump-command "2026-11-03"
        (neoment-room-jump-to-date))
      (should (equal (plist-get (car (neoment-room-test-jump-lookups)) :query)
                     '((ts . "1793664000000") (dir . "f")))))))

(ert-deftest neoment-room-jump-to-date-future ()
  (neoment-room-test
    (neoment-room-test-jump nil nil
      (let ((from (point)))
        (neoment-room-test-jump-command "2026-12-25"
          (neoment-room-jump-to-date))
        (should-not neoment-test--requests)
        (should (= (point) from))
        (should (neoment-test-message-p "That date is in the future"))))))

(ert-deftest neoment-room-jump-to-date-other-day ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$mon" "monday" (neoment-room-test-ts 8 15 0 9))
    (neoment-room-test-jump-new room)
    (neoment-room-test-jump
        (list `(:ok ((event_id . "$mon")
                     (origin_server_ts . ,(neoment-room-test-ts 8 15 0 9)))))
        nil
      (neoment-room-test-jump-command "2026-11-07"
        (neoment-room-jump-to-date))
      (should (equal (get-text-property (point) 'neoment-message) "$mon"))
      (should (neoment-test-message-p
               "Jumped to 2026-11-07 (first message on 2026-11-09 08:15)")))))

(ert-deftest neoment-room-jump-to-date-fallback ()
  ;; No message after: one dir=b request, then the latest before.
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-room-test-jump
        (list neoment-room-test-not-found
              `(:ok ((event_id . "$b") (origin_server_ts . ,(neoment-room-test-ts 10 3 0)))))
        nil
      (goto-char (point-min))
      (neoment-room-test-jump-command "2026-12-01"
        (neoment-room-jump-to-date))
      (should (equal (mapcar (lambda (r) (alist-get 'dir (plist-get r :query)))
                             (neoment-room-test-jump-lookups))
                     '("f" "b")))
      (should (equal (get-text-property (point) 'neoment-message) "$b"))
      (should (equal (car (last neoment-test--messages))
                     "[Neoment] No messages after 2026-12-01; showing the latest before it"))))
  ;; Nothing in either direction.
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-room-test-jump
        (list neoment-room-test-not-found neoment-room-test-not-found)
        nil
      (let ((from (point)))
        (neoment-room-test-jump-command "2026-12-01"
          (neoment-room-jump-to-date))
        (should (= (length (neoment-room-test-jump-lookups)) 2))
        (should (= (point) from))
        (should (neoment-test-message-p "No messages found near 2026-12-01"))))))

(ert-deftest neoment-room-jump-to-date-errors ()
  (pcase-dolist (`(,answer . ,text)
                 '(((:error (:status 404 :errcode "M_UNRECOGNIZED" :error "Unrecognized"))
                    . "This server does not support jumping to a date")
                   ((:error (:status 405))
                    . "This server does not support jumping to a date")
                   ((:error (:status 403 :errcode "M_FORBIDDEN" :error "Not allowed"))
                    . "Error jumping to date: Not allowed")))
    (neoment-room-test
      (neoment-room-test-jump-around room)
      (neoment-room-test-jump (list answer) nil
        (let ((from (point)))
          (neoment-room-test-jump-command "2026-11-23"
            (neoment-room-jump-to-date))
          (should (= (length neoment-test--requests) 1))
          (should (= (point) from))
          (should (neoment-test-message-p text)))))))

(ert-deftest neoment-room-jump-to-date-context ()
  ;; An older event: one context request, no history request.
  (neoment-room-test
    (neoment-room-test-jump-new room)
    (setf (neoment-room-prev-batch room) "t0")
    (let ((contexts (list (neoment-room-test-context
                           (neoment-room-test-page-msg "$e" (neoment-room-test-ts 9 0 0))
                           :before (list (neoment-room-test-page-msg
                                          "$d" (neoment-room-test-ts 8 0 0)))))))
      (neoment-room-test-jump
          (list `(:ok ((event_id . "$e") (origin_server_ts . ,(neoment-room-test-ts 9 0 0)))))
          nil
        (cl-letf* ((http (symbol-function 'neoment-http-request))
                   ((symbol-function 'neoment-http-request)
                    (lambda (&rest args)
                      (if (string-search "/context/" (plist-get args :url))
                          (progn (setq neoment-test--requests
                                       (append neoment-test--requests (list args)))
                                 (funcall (plist-get args :callback) (pop contexts)))
                        (apply http args)))))
          (neoment-room-test-jump-command "2026-11-23"
            (neoment-room-jump-to-date)))
        (should (= (length (neoment-test-requests-to "/context/")) 1))
        (should-not (neoment-test-requests-to "/messages"))
        (should-not questions)
        (should (neoment-room-detached room))
        (should (equal (get-text-property (point) 'neoment-message) "$e"))
        (should (equal (car (last neoment-test--messages)) "[Neoment] Jumped to 2026-11-23")))))
  ;; A failed context request: the error, and point does not move.
  (neoment-room-test
    (neoment-room-test-jump-new room)
    (neoment-room-test-jump
        (list `(:ok ((event_id . "$e") (origin_server_ts . ,(neoment-room-test-ts 9 0 0)))))
        nil
      (goto-char (point-max))
      (let ((from (point)))
        (neoment-room-test-jump-command "2026-11-23"
          (neoment-room-jump-to-date))
        (funcall (plist-get (car (neoment-test-requests-to "/context/")) :callback)
                 '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too many requests")))
        (should (= (point) from))
        (should-not (neoment-room-detached room))
        (should (neoment-test-message-p "Error jumping to date: Too many requests"))))))

(ert-deftest neoment-room-jump-to-date-from-thread ()
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-room-test-jump
        (list `(:ok ((event_id . "$a") (origin_server_ts . ,(neoment-room-test-ts 9 58 0)))))
        nil
      (delete-other-windows)
      (goto-char (point-max))
      (let ((thread (neoment-room-open-thread-buffer "!r:s" "$a")))
        (unwind-protect
            (progn
              (should (eq (window-buffer) thread))
              (with-current-buffer thread
                (neoment-room-test-jump-command "2026-11-23"
                  (neoment-room-jump-to-date)))
              (should (eq (window-buffer) buffer))
              (with-current-buffer buffer
                (should (equal (get-text-property (point) 'neoment-message) "$a")))
              (should (neoment-test-message-p "Jumped to 2026-11-23")))
          (kill-buffer thread))))))

;; State notices are skipped when choosing the nearest message.
(ert-deftest neoment-room-goto-nearest-message-skips-state ()
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-events-handle
     room (neoment-test-event "m.room.topic" :id "$topic" :ts (neoment-room-test-ts 10 1 0)
                              :sender "@bob:s" :state-key ""
                              :content '((topic . "New topic"))))
    (neoment-room-test-jump nil nil
      (should (text-property-any (point-min) (point-max) 'neoment-state t))
      (goto-char (point-min))
      (let ((landed (neoment-room--goto-nearest-message "$r" (neoment-room-test-ts 10 0 0))))
        (should (equal (neoment-message-id landed) "$b"))
        (should (equal (get-text-property (point) 'neoment-message) "$b")))
      ;; The state notice itself returned: the next message too.
      (goto-char (point-min))
      (should (equal (neoment-message-id
                      (neoment-room--goto-nearest-message "$topic" (neoment-room-test-ts 10 1 0)))
                     "$b"))
      (should (equal (get-text-property (point) 'neoment-message) "$b")))))

;; The other-day message names the time of the message landed on.
(ert-deftest neoment-room-jump-to-date-landed-time ()
  (neoment-room-test
    (neoment-room-test-handle-msg room "$mon" "monday" (neoment-room-test-ts 8 15 0 9))
    (neoment-room-test-jump-new room)
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$r" :ts (neoment-room-test-ts 7 0 0 9)
                              :sender "@bob:s"
                              :content '((m.relates_to . ((rel_type . "m.annotation")
                                                          (event_id . "$mon")
                                                          (key . "+"))))))
    (neoment-room-test-jump
        (list `(:ok ((event_id . "$r") (origin_server_ts . ,(neoment-room-test-ts 7 0 0 9)))))
        nil
      (neoment-room-test-jump-command "2026-11-07"
        (neoment-room-jump-to-date))
      (should (equal (get-text-property (point) 'neoment-message) "$mon"))
      (should (equal (car (last neoment-test--messages))
                     "[Neoment] Jumped to 2026-11-07 (first message on 2026-11-09 08:15)")))))

;; The real `org-read-date': a date without a year is this year's.
(ert-deftest neoment-room-jump-to-date-without-year ()
  (require 'org)
  (neoment-room-test
    (setf (neoment-room-prev-batch room) "t0")
    (neoment-room-test-jump (list 'pending) nil
      (let ((now (encode-time (list 0 0 12 24 12 2026 nil nil 0)))
            (org-read-date-popup-calendar nil)
            (org-read-date-prefer-future t))
        (cl-letf (((symbol-function 'current-time) (lambda () now))
                  ((symbol-function 'read-string) (lambda (&rest _) "11-03")))
          (neoment-room-jump-to-date)))
      (should-not (neoment-test-message-p "That date is in the future"))
      (should (neoment-test-message-p "Looking up 2026-11-03..."))
      (should (equal (plist-get (car (neoment-room-test-jump-lookups)) :query)
                     '((ts . "1793664000000") (dir . "f")))))))

;; The mark goes where point was when `j' was pressed, even when point
;; moved while the lookup was pending.
(ert-deftest neoment-room-jump-to-date-mark-origin ()
  (neoment-room-test
    (neoment-room-test-jump-around room)
    (neoment-room-test-jump-new room)
    (neoment-room-test-jump (list 'pending) nil
      (let ((start (lambda () (neoment-room--shown-message-position "$new"))))
        (goto-char (+ (funcall start) 3))
        (neoment-room-test-jump-command "2026-11-23"
          (neoment-room-jump-to-date))
        (goto-char (point-max))
        (funcall (plist-get (car (neoment-room-test-jump-lookups)) :callback)
                 `(:ok ((event_id . "$a") (origin_server_ts . ,(neoment-room-test-ts 9 58 0)))))
        (should (equal (get-text-property (point) 'neoment-message) "$a"))
        (should (= (mark t) (+ (funcall start) 3)))))))

;; A jump that shows a window sets the mark when the latest messages are
;; shown again.
(ert-deftest neoment-room-jump-to-date-mark-back-from-window ()
  (neoment-room-test
    (neoment-room-test-jump-new room)
    (neoment-room-test-jump
        (list `(:ok ((event_id . "$e") (origin_server_ts . ,(neoment-room-test-ts 9 0 0)))))
        nil
      (goto-char (neoment-room--shown-message-position "$new"))
      (neoment-room-test-jump-command "2026-11-23"
        (neoment-room-jump-to-date))
      (funcall (plist-get (car (neoment-test-requests-to "/context/")) :callback)
               (neoment-room-test-context
                (neoment-room-test-page-msg "$e" (neoment-room-test-ts 9 0 0))))
      (should (neoment-room-detached room))
      (should (equal (get-text-property (point) 'neoment-message) "$e"))
      (neoment-room-goto-live)
      (should (= (point) (point-max)))
      (goto-char (mark t))
      (should (equal (get-text-property (point) 'neoment-message) "$new")))))

;; Killing the room buffer while the lookup is pending: nothing happens.
(ert-deftest neoment-room-jump-to-date-killed-buffer ()
  (neoment-room-test
    (neoment-room-test-jump-new room)
    (setf (neoment-room-prev-batch room) "t0")
    (neoment-room-test-jump (list 'pending) nil
      (neoment-room-test-jump-command "2026-11-23"
        (neoment-room-jump-to-date))
      (should (= (length neoment-test--requests) 1))
      (kill-buffer buffer)
      (setq neoment-test--messages nil)
      (funcall
       (plist-get (car (neoment-room-test-jump-lookups)) :callback)
       `(:ok ((event_id . "$e") (origin_server_ts . ,(neoment-room-test-ts 9 0 0)))))
      (should (= (length neoment-test--requests) 1))
      (should-not neoment-test--messages))))

(ert-deftest neoment-room-jump-to-date-keys ()
  (should (eq (keymap-lookup neoment-room-mode-map "j") 'neoment-room-jump-to-date))
  (should (memq 'neoment-room-jump-to-date
                (flatten-tree (transient-get-suffix 'neoment-room-menu "j")))))

;;;; Call marker

(ert-deftest neoment-room-header-line-call ()
  (neoment-room-test
    (setf (neoment-room-topic room) "Daily chat")
    (neoment-room-test-msg room "$a" "@alice:s" "hi" (neoment-room-test-ts 9 12 44))
    (puthash "_@alice:s_DEV" (+ (neoment--now-ms) 3600000)
             (neoment-room-call-members room))
    (let ((buffer (generate-new-buffer "x")))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer buffer "!r:s")
            (with-current-buffer buffer
              (should (equal (neoment-room--header-line)
                             "dev [call in progress] - Daily chat"))
              (setf (neoment-room-topic room) "")
              (should (equal (neoment-room--header-line) "dev [call in progress]"))
              (setf (neoment-room-topic room) "Daily chat")
              (setq neoment--thread-root-id "$a")
              (should (equal (neoment-room--header-line)
                             "🧵 Thread in dev [call in progress]"))
              (setq neoment--thread-root-id nil)
              ;; The only member leaves.
              (neoment-events-handle
               room (neoment-test-event "org.matrix.msc3401.call.member"
                                        :state-key "_@alice:s_DEV"
                                        :ts (neoment--now-ms) :content nil))
              (should (equal (neoment-room--header-line) "dev - Daily chat"))))
        (kill-buffer buffer)))))

;;;; Thread history (issue #319)

(defun neoment-room-test-thread-reply-event (id ts &optional extra)
  "Return Bob's reply event ID at TS in the thread $root, with EXTRA fields."
  `((type . "m.room.message") (event_id . ,id) (sender . "@bob:s")
    (origin_server_ts . ,ts)
    (content . ((msgtype . "m.text") (body . ,id)
                (m.relates_to . ((rel_type . "m.thread") (event_id . "$root")))))
    ,@extra))

(defun neoment-room-test-root-event (count &optional ts)
  "Return Alice's root event $root with the server COUNT, at TS."
  `((type . "m.room.message") (event_id . "$root") (sender . "@alice:s")
    (origin_server_ts . ,(or ts (neoment-room-test-ts 9 0 0)))
    (content . ((msgtype . "m.text") (body . "root")))
    (unsigned . ((m.relations . ((m.thread . ((count . ,count)))))))))

(defun neoment-room-test-thread-page (next &rest events)
  "Return a thread page result with the token NEXT (nil for none) and EVENTS."
  `(:ok ((chunk . ,events) ,@(and next `((next_batch . ,next))))))

(defun neoment-room-test-answer (path result)
  "Answer the latest request whose URL contains PATH with RESULT."
  (funcall (plist-get (car (last (neoment-test-requests-to path))) :callback) result))

(defun neoment-room-test-thread-entry (room)
  "Return the thread history entry of ROOM's thread $root."
  (neoment-room--thread-entry room "$root"))

(defun neoment-room-test-ids-in (text &rest ids)
  "Return non-nil when TEXT shows IDS once each, in that order."
  (let ((positions (mapcar (lambda (id) (string-search id text)) ids)))
    (and (seq-every-p #'identity positions)
         (seq-every-p (lambda (id)
                        (not (string-search id text (1+ (string-search id text)))))
                      ids)
         (apply #'< positions))))

(ert-deftest neoment-room-fetch-thread-pages ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0)
                           :thread-replies-count 5)
    (let ((results nil))
      (neoment-room--fetch-thread room "$root" (lambda (r) (push r results)))
      (let ((req (car (last neoment-test--requests))))
        (should (memq (plist-get req :method) '(nil get)))
        (should (equal (plist-get req :url)
                       (concat "https://hs.example/_matrix/client/v1/rooms/%21r%3As"
                               "/relations/%24root/m.thread")))
        (should (equal (plist-get req :query) '((dir . "b") (limit . "50")))))
      (should (plist-get (neoment-room-test-thread-entry room) :loading))
      (neoment-room-test-answer
       "/relations/" (neoment-room-test-thread-page
                      "t2"
                      (neoment-room-test-thread-reply-event "$r5" (neoment-room-test-ts 9 5 0))
                      (neoment-room-test-thread-reply-event "$r4" (neoment-room-test-ts 9 4 0))))
      (should results)
      (let ((entry (neoment-room-test-thread-entry room)))
        (should (equal (plist-get entry :next) "t2"))
        (should-not (plist-get entry :loading)))
      ;; Stored as thread-only history: the root's count is unchanged.
      (should (neoment-message-thread-only (neoment-room-get-message room "$r5")))
      (should (= (neoment-message-thread-replies-count (neoment-room-get-message room "$root"))
                 5))
      ;; The next page starts at the token; no token means the end.
      (neoment-room--fetch-thread room "$root" nil)
      (should (equal (plist-get (car (last neoment-test--requests)) :query)
                     '((dir . "b") (limit . "50") (from . "t2"))))
      (neoment-room-test-answer
       "/relations/" (neoment-room-test-thread-page
                      nil (neoment-room-test-thread-reply-event "$r3" (neoment-room-test-ts 9 3 0))))
      (should (eq (plist-get (neoment-room-test-thread-entry room) :next) 'end))
      ;; Oldest first under the root in the thread buffer, not in the room.
      (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$root")
                                        "root" "$r3" "$r4" "$r5"))
      (should-not (string-search "$r4" (neoment-room-test-plain "!r:s")))
      ;; The page size option.
      (let ((neoment-thread-page-size 20))
        (neoment-room--fetch-thread room "$root" nil))
      (should (equal (plist-get (car (last neoment-test--requests)) :query)
                     '((dir . "b") (limit . "20")))))))

(ert-deftest neoment-room-unsupported-endpoint ()
  (should (neoment-room--unsupported-endpoint-p '(:status 400 :errcode "M_UNRECOGNIZED")))
  (should (neoment-room--unsupported-endpoint-p '(:status 404 :errcode "M_UNRECOGNIZED")))
  (should (neoment-room--unsupported-endpoint-p '(:status 404)))
  (should (neoment-room--unsupported-endpoint-p '(:status 405)))
  (should-not (neoment-room--unsupported-endpoint-p '(:status 404 :errcode "M_NOT_FOUND")))
  (should-not (neoment-room--unsupported-endpoint-p '(:status 500)))
  (should-not (neoment-room--unsupported-endpoint-p '(:error "Timeout"))))

(ert-deftest neoment-room-fetch-thread-unsupported ()
  (neoment-room-test
    (neoment-room-test-thread-messages room)
    (dolist (err '((:status 404 :errcode "M_UNRECOGNIZED") (:status 404)))
      (clrhash (neoment-room-thread-batches room))
      (setq neoment-test--messages nil)
      (dotimes (_ 2)
        (neoment-room--fetch-thread room "$root" nil)
        (neoment-room-test-answer "/relations/" `(:error ,err)))
      (should (plist-get (neoment-room-test-thread-entry room) :unsupported))
      ;; Said once per thread.
      (should (equal neoment-test--messages
                     '("[Neoment] This server does not support thread history"))))
    ;; The thread buffer shows the replies of the room timeline.
    (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$root")
                                      "root" "first reply" "second reply"))
    ;; A 404 M_NOT_FOUND is a failure.
    (clrhash (neoment-room-thread-batches room))
    (neoment-room--fetch-thread room "$root" nil)
    (neoment-room-test-answer
     "/relations/" '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Event not found")))
    (should (plist-get (neoment-room-test-thread-entry room) :failed))
    (should-not (plist-get (neoment-room-test-thread-entry room) :unsupported))
    (should (neoment-test-message-p "Error loading the thread: Event not found"))))

(ert-deftest neoment-room-late-thread-pages-dropped ()
  (dolist (stop (list (lambda (room) (neoment-room-set-tracked room nil))
                      (lambda (room)
                        (neoment-room-set-tracked room nil)
                        (neoment-room-set-tracked room t))
                      (lambda (_room) (neoment-test-new-client))))
    (neoment-room-test
      (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
      (let ((neoment-ui--dirty (make-hash-table :test 'eq))
            (called nil))
        (neoment-room-test-thread
          (neoment-room--fetch-thread room "$root" (lambda (_) (setq called t)))
          (neoment-room--fetch-thread-root room "$old" nil (lambda () (setq called t)))
          (funcall stop room)
          (setq neoment-test--messages nil)
          (clrhash neoment-ui--dirty)
          (neoment-room-test-answer
           "/relations/" (neoment-room-test-thread-page
                          "t2" (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0))))
          (neoment-room-test-answer
           "/event/" `(:ok ((type . "m.room.message") (event_id . "$old") (sender . "@alice:s")
                            (origin_server_ts . 5) (content . ((msgtype . "m.text")
                                                                (body . "old"))))))
          (should-not called)
          (should-not (neoment-room-get-message room "$r1"))
          (should-not (neoment-room-get-message room "$old"))
          (should-not (gethash buffer neoment-ui--dirty))
          (should-not neoment-test--messages)
          ;; An error is not shown either.
          (neoment-room--fetch-thread room "$root" nil)
          (funcall stop room)
          (neoment-room-test-answer "/relations/" '(:error (:error "Timeout")))
          (should-not neoment-test--messages))))))

(ert-deftest neoment-room-open-old-thread ()
  (neoment-room-test
    (neoment-room-test-msg room "$new" "@alice:s" "new" (neoment-room-test-ts 12 0 0))
    (save-window-excursion
      (let* ((ready 0)
             (buffer (neoment-room-open-thread-buffer "!r:s" "$root" nil
                                                      (lambda () (cl-incf ready)))))
        (unwind-protect
            (progn
              (should (equal (buffer-name buffer) "*neoment-thread: unknown author in dev*"))
              (should (neoment-test-requests-to "/v3/rooms/%21r%3As/event/%24root"))
              (should (equal (plist-get (car (neoment-test-requests-to "/relations/")) :url)
                             (concat "https://hs.example/_matrix/client/v1/rooms/%21r%3As"
                                     "/relations/%24root/m.thread")))
              (should (equal (neoment-room-test-plain "!r:s" "$root") "Loading thread..."))
              (neoment-room-test-answer
               "/relations/" (neoment-room-test-thread-page
                              nil
                              (neoment-room-test-thread-reply-event "$r2" (neoment-room-test-ts 9 2 0))
                              (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0))))
              (should (= ready 0))
              (neoment-room-test-answer "/event/" `(:ok ,(neoment-room-test-root-event 2)))
              (should (= ready 1))
              ;; The root comes first in the thread buffer only.
              (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$root")
                                                "root" "$r1" "$r2"))
              (should (neoment-message-thread-only (neoment-room-get-message room "$root")))
              (should-not (string-search "root" (neoment-room-test-plain "!r:s")))
              ;; Opened again: nothing is requested.
              (let ((count (length neoment-test--requests))
                    (again 0))
                (neoment-room-open-thread-buffer "!r:s" "$root" nil (lambda () (cl-incf again)))
                (should (= (length neoment-test--requests) count))
                (should (= again 1))))
          (kill-buffer buffer))))))

(ert-deftest neoment-room-thread-page-duplicates-and-edits ()
  (neoment-room-test
    ;; The root and $r1 came from the timeline.
    (neoment-events-handle-multiple
     room (list (neoment-room-test-root-event 2)
                (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0))))
    (let ((edit `((type . "m.room.message") (event_id . "$e2") (sender . "@bob:s")
                  (origin_server_ts . ,(neoment-room-test-ts 9 3 0))
                  (content . ((msgtype . "m.text") (body . "* fixed")
                              (m.new_content . ((msgtype . "m.text") (body . "fixed")))
                              (m.relates_to . ((rel_type . "m.replace")
                                               (event_id . "$r2"))))))))
      (neoment-room--fetch-thread room "$root" nil)
      (neoment-room-test-answer
       "/relations/"
       (neoment-room-test-thread-page
        nil
        (neoment-room-test-thread-reply-event
         "$r2" (neoment-room-test-ts 9 2 0)
         `((unsigned . ((m.relations . ((m.replace . ,edit)))))))
        (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0)))))
    (let ((text (neoment-room-test-plain "!r:s" "$root")))
      (should (neoment-room-test-ids-in text "root" "$r1" "fixed (edited)")))
    (should-not (neoment-message-thread-only (neoment-room-get-message room "$r1")))
    (should (= (neoment-message-thread-replies-count (neoment-room-get-message room "$root"))
               2))))

(ert-deftest neoment-room-thread-loading-text ()
  ;; Nothing loaded and the first page fails.
  (neoment-room-test
    (neoment-room--load-thread "!r:s" "$root" nil nil)
    (should (equal (neoment-room-test-plain "!r:s" "$root") "Loading thread..."))
    (neoment-room-test-answer "/event/" '(:error (:error "Timeout")))
    (neoment-room-test-answer "/relations/" '(:error (:error "Timeout")))
    (should (equal (neoment-room-test-plain "!r:s" "$root") "Could not load the thread"))
    (should (neoment-test-message-p "Error loading the thread: Timeout")))
  ;; The timeline holds two replies: they are still shown.
  (neoment-room-test
    (neoment-room-test-msg room "$r1" "@bob:s" "first reply" (neoment-room-test-ts 9 1 0)
                           :thread-root-id "$root")
    (neoment-room-test-msg room "$r2" "@bob:s" "second reply" (neoment-room-test-ts 9 2 0)
                           :thread-root-id "$root")
    (neoment-room--load-thread "!r:s" "$root" nil nil)
    (neoment-room-test-answer "/relations/" '(:error (:error "Timeout")))
    (let ((text (neoment-room-test-plain "!r:s" "$root")))
      (should (neoment-room-test-ids-in text "first reply" "second reply"))
      (should-not (string-search "Could not load" text)))
    (should (neoment-test-message-p "Error loading the thread: Timeout"))))

(ert-deftest neoment-room-thread-only-messages ()
  (neoment-room-test
    (neoment-room-test-msg room "$m" "@carol:s" "main" (neoment-room-test-ts 9 0 0 20))
    (neoment-room--apply-thread-events
     room (list (neoment-room-test-root-event 2 (neoment-room-test-ts 9 0 0 1))))
    ;; Hidden in the room buffer, at the top of the thread buffer.
    (should-not (string-search "root" (neoment-room-test-plain "!r:s")))
    (should (string-search "root" (neoment-room-test-plain "!r:s" "$root")))
    ;; Room history reaches the root.
    (neoment-events-handle-history-page
     room `((chunk . (,(neoment-room-test-root-event 2 (neoment-room-test-ts 9 0 0 1))))))
    (should-not (neoment-message-thread-only (neoment-room-get-message room "$root")))
    (let ((text (neoment-room-test-plain "!r:s")))
      (should (neoment-room-test-ids-in text "root" "2 replies" "main")))))

(ert-deftest neoment-room-load-previous-in-thread ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0)
                           :thread-replies-count 5)
    (puthash "$root" '(:next "t2") (neoment-room-thread-batches room))
    (neoment-room--apply-thread-events
     room (list (neoment-room-test-thread-reply-event "$r5" (neoment-room-test-ts 9 5 0))
                (neoment-room-test-thread-reply-event "$r4" (neoment-room-test-ts 9 4 0))))
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (goto-char (point-min))
      (search-forward "$r5")
      (neoment-room-load-previous)
      (should (neoment-test-message-p "Loading more replies..."))
      (should (equal (plist-get (car (last (neoment-test-requests-to "/relations/"))) :query)
                     '((dir . "b") (limit . "50") (from . "t2"))))
      ;; A second P while the page loads.
      (neoment-room-load-previous)
      (should (neoment-test-message-p "Already loading"))
      (should (= (length (neoment-test-requests-to "/relations/")) 1))
      (neoment-room-test-answer
       "/relations/" (neoment-room-test-thread-page
                      nil
                      (neoment-room-test-thread-reply-event "$r3" (neoment-room-test-ts 9 3 0))
                      (neoment-room-test-thread-reply-event "$r2" (neoment-room-test-ts 9 2 0))))
      (should (neoment-test-message-p "Replies loaded"))
      (should (neoment-room-test-ids-in (buffer-string) "root" "$r2" "$r3" "$r4" "$r5"))
      ;; Point stays on $r5.
      (should (equal (neoment-message-id (neoment-room-message-at-point)) "$r5"))
      ;; The end of the thread.
      (neoment-room-load-previous)
      (should (neoment-test-message-p "No more replies to load"))
      (should (= (length (neoment-test-requests-to "/relations/")) 1))
      (should-not (neoment-test-requests-to "/messages"))
      ;; Without thread history, P loads room history.
      (puthash "$root" '(:unsupported t) (neoment-room-thread-batches room))
      (neoment-room-load-previous)
      (should (neoment-test-requests-to "/messages"))
      (should (= (length (neoment-test-requests-to "/relations/")) 1)))))

(ert-deftest neoment-room-thread-page-sends-receipt ()
  (neoment-room-test
    (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-msg room "$r1" "@bob:s" "first reply" (neoment-room-test-ts 9 1 0)
                           :thread-root-id "$root")
    (let ((neoment-ui--dirty (make-hash-table :test 'eq)))
      (neoment-room-test-thread
        (neoment-room-render-buffer)
        (should (string-suffix-p "/%24r1" (plist-get (car (last (neoment-room-test-receipt-requests)))
                                                     :url)))
        ;; A page with a newer reply moves the receipt.
        (neoment-room--fetch-thread room "$root" nil)
        (neoment-room-test-answer
         "/relations/" (neoment-room-test-thread-page
                        "t2" (neoment-room-test-thread-reply-event "$r2" (neoment-room-test-ts 9 2 0))))
        (neoment-ui-flush)
        (let ((req (car (last (neoment-room-test-receipt-requests)))))
          (should (string-suffix-p "/%24r2" (plist-get req :url)))
          (should (equal (plist-get req :json) '((thread_id . "$root")))))
        ;; After m on $r1, a page does not move it.
        (goto-char (point-min))
        (search-forward "first reply")
        (neoment-room-set-read-marker)
        (let ((count (length (neoment-room-test-receipt-requests))))
          (neoment-room--fetch-thread room "$root" nil)
          (neoment-room-test-answer
           "/relations/" (neoment-room-test-thread-page
                          nil (neoment-room-test-thread-reply-event "$r0" (neoment-room-test-ts 8 0 0))))
          (neoment-ui-flush)
          (should (= (length (neoment-room-test-receipt-requests)) count)))))))

(defmacro neoment-room-test-thread-jump (pages &rest body)
  "Run BODY in a room buffer whose thread page requests answer PAGES.
PAGES is a list of thread page results, served in order; `served'
counts the pages requested and `questions' collects the questions.
Thread buffers are killed afterwards."
  (declare (indent 1))
  `(let ((pages ,pages)
         (served 0)
         (questions nil))
     (neoment-test-with-http
         (lambda (args)
           (if (not (string-search "/relations/" (plist-get args :url)))
               'pending
             (cl-incf served)
             (or (pop pages) (error "No more pages"))))
       (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t)))
         (save-window-excursion
           (let ((buffer (neoment-room-test-buffer)))
             (unwind-protect
                 (progn (switch-to-buffer buffer)
                        (with-current-buffer buffer ,@body))
               (when-let* ((thread (neoment-room--find-buffer "!r:s" "$root")))
                 (kill-buffer thread))
               (kill-buffer buffer))))))))

(ert-deftest neoment-room-goto-pinned-reply-in-older-thread-page ()
  (let ((reply (lambda ()
                 (neoment-message--create :id "$r1" :sender "@bob:s" :thread-root-id "$root"
                                          :timestamp (neoment-room-test-ts 9 1 0)))))
    ;; In the second page: both pages load, with no question.
    (neoment-room-test
      (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
      (neoment-room-test-thread-jump
          (list (neoment-room-test-thread-page
                 "t2" (neoment-room-test-thread-reply-event "$r5" (neoment-room-test-ts 9 5 0)))
                (neoment-room-test-thread-page
                 nil (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0))))
        (neoment-room--goto-pinned "!r:s" "$r1" (funcall reply))
        (should (= served 2))
        (should-not questions)
        (should (eq (current-buffer) (neoment-room--find-buffer "!r:s" "$root")))
        (should (equal (get-text-property (point) 'neoment-message) "$r1"))
        (should (neoment-test-message-p "Found pinned message"))))
    ;; In no page of the thread.
    (neoment-room-test
      (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
      (neoment-room-test-thread-jump
          (list (neoment-room-test-thread-page
                 "t2" (neoment-room-test-thread-reply-event "$r5" (neoment-room-test-ts 9 5 0)))
                (neoment-room-test-thread-page
                 nil (neoment-room-test-thread-reply-event "$r4" (neoment-room-test-ts 9 4 0))))
        (neoment-room--goto-pinned "!r:s" "$r1" (funcall reply))
        (should (= served 2))
        (should (equal (car (last neoment-test--messages))
                       "[Neoment] The pinned message was not found in its thread"))))
    ;; Waiting for the first page.
    (neoment-room-test
      (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
      (neoment-room-test-thread-jump (list 'pending)
        (neoment-room--goto-pinned "!r:s" "$r1" (funcall reply))
        (should-not (neoment-test-message-p "The pinned message was not found in its thread"))
        (neoment-room-test-answer
         "/relations/" (neoment-room-test-thread-page
                        nil (neoment-room-test-thread-reply-event "$r1" (neoment-room-test-ts 9 1 0))))
        (should (equal (get-text-property (point) 'neoment-message) "$r1"))))
    ;; A server without thread history.
    (neoment-room-test
      (neoment-room-test-msg room "$root" "@alice:s" "root" (neoment-room-test-ts 9 0 0))
      (neoment-room-test-thread-jump (list '(:error (:status 400 :errcode "M_UNRECOGNIZED")))
        (neoment-room--goto-pinned "!r:s" "$r1" (funcall reply))
        (should (= served 1))
        (should (neoment-test-message-p "The pinned message was not found in its thread"))))))

;;;; Detached windows (issue #321)

(defun neoment-room-test-old (id h m)
  "Return a message event ID of 20 November at H:M, from Alice."
  (neoment-room-test-page-msg id (neoment-room-test-ts h m 0 20)))

(defun neoment-room-test-answer-last (path result)
  "Answer the latest captured request whose URL holds PATH with RESULT."
  (funcall (plist-get (car (last (neoment-test-requests-to path))) :callback) result))

(defun neoment-room-test-shown-ids ()
  "Return the keys of the messages of the current buffer, in buffer order."
  (let ((ids nil) (pos (point-min)))
    (while (< pos (point-max))
      (let ((key (get-text-property pos 'neoment-message)))
        (when (and key (not (equal key (car ids))))
          (push key ids)))
      (setq pos (or (next-single-property-change pos 'neoment-message) (point-max))))
    (nreverse ids)))

(defun neoment-room-test-live (room)
  "Handle the live messages $l1 at 11:00 and $l2 at 12:00 in ROOM."
  (neoment-room-test-handle-msg room "$l1" "live one" (neoment-room-test-ts 11 0 0))
  (neoment-room-test-handle-msg room "$l2" "live two" (neoment-room-test-ts 12 0 0))
  (setf (neoment-room-prev-batch room) "t0"))

(defun neoment-room-test-open-window (&optional id &rest props)
  "Go to ID (default $e) of !r:s and answer its window.
The window holds $w1 at 08:00, ID at 08:10 and $w2 at 08:20 of
20 November; PROPS are passed to `neoment-room-test-context'."
  (let ((id (or id "$e")))
    (neoment-room-goto-event "!r:s" id)
    (neoment-room-test-answer-last
     "/context/"
     (apply #'neoment-room-test-context (neoment-room-test-old id 8 10)
            (append props
                    (list :before (list (neoment-room-test-old "$w1" 8 0))
                          :after (list (neoment-room-test-old "$w2" 8 20))))))))

(defmacro neoment-room-test-detached (&rest body)
  "Run BODY in the selected room buffer `buffer' of !r:s with live messages.
The room holds $l1 and $l2 (see `neoment-room-test-live'); requests stay
pending, see `neoment-room-test-answer-last'."
  (declare (indent 0))
  `(neoment-room-test
     (neoment-room-test-live room)
     (neoment-room-test-window nil nil
       (neoment-room-render-buffer)
       (goto-char (point-max))
       ,@body)))

(ert-deftest neoment-room-detached-slot-lifetime ()
  (neoment-room-test
    (setf (neoment-room-detached room) (neoment-segment--create :anchor "$e"))
    (neoment-room-set-tracked room nil)
    (should-not (neoment-room-detached room))
    (setf (neoment-room-detached room) (neoment-segment--create :anchor "$e"))
    (neoment-room-set-tracked room t)
    (should-not (neoment-room-detached room))
    ;; Never saved, and not needed to load.
    (setf (neoment-room-detached room) (neoment-segment--create :anchor "$e"))
    (let ((json (neoment-storage--room-to-json room)))
      (should-not (string-search "detached" (format "%S" json)))
      (should-not (string-search "$e" (format "%S" json)))
      (should-not (neoment-room-detached
                   (neoment-storage--room-from-json
                    (neoment-json-decode (neoment-json-encode json))))))))

(ert-deftest neoment-room-api-context ()
  (let (sent)
    (cl-letf (((symbol-function 'neoment-api-request)
               (lambda (method path &rest args) (setq sent (list method path args)))))
      (neoment-api-room-context "!r:s" "$e:s" 20 #'ignore))
    (should (eq (nth 0 sent) 'get))
    (should (equal (nth 1 sent) "/_matrix/client/v3/rooms/%21r%3As/context/%24e%3As"))
    (should (equal (plist-get (nth 2 sent) :query)
                   '((limit . "20") (filter . "{\"lazy_load_members\":true}"))))
    (should (eq (plist-get (nth 2 sent) :callback) #'ignore))))

(ert-deftest neoment-room-note-page ()
  ;; A window page that brings a live id joins the live timeline.
  (neoment-room-test
    (neoment-room-test-live room)
    (let ((segment (neoment-segment--create)))
      (puthash "$w" t (neoment-segment-ids segment))
      (setf (neoment-room-detached room) segment)
      (let ((live (neoment-room--live-ids room segment '("$l1" "$w" "$new"))))
        (should (equal live '("$l1")))
        (should (neoment-room--note-page room '("$l1" "$new") segment live))
        (should-not (neoment-room-detached room))
        (should (gethash "$new" (neoment-segment-ids segment))))))
  ;; A message loaded only for a thread is not live.
  (neoment-room-test
    (neoment-room--apply-thread-events
     room (list (neoment-room-test-root-event 2 (neoment-room-test-ts 9 0 0 1))))
    (should (gethash "$root" (neoment-room-events room)))
    (let ((segment (neoment-segment--create)))
      (setf (neoment-room-detached room) segment)
      (should-not (neoment-room--live-ids room segment '("$root")))
      (should-not (neoment-room--note-page room '("$root") segment nil))
      (should (eq (neoment-room-detached room) segment))))
  ;; A newer page that reached the live end joins.
  (neoment-room-test
    (let ((segment (neoment-segment--create)))
      (setf (neoment-room-detached room) segment)
      (should (neoment-room--note-page room '("$a") segment nil t))
      (should-not (neoment-room-detached room))))
  ;; A live page that brings an event of the window joins.
  (neoment-room-test
    (let ((segment (neoment-segment--create)))
      (puthash "$w" t (neoment-segment-ids segment))
      (setf (neoment-room-detached room) segment)
      (should-not (neoment-room--note-page room '("$x") 'live))
      (should (neoment-room--note-page room '("$x" "$w") 'live))
      (should-not (neoment-room-detached room))))
  ;; A gap starting before the window moves its line above it.
  (neoment-room-test
    (neoment-room-test-handle-msg room "$s" "stop" (neoment-room-test-ts 8 0 0))
    (neoment-room-test-handle-msg room "$w1" "w1" (neoment-room-test-ts 9 0 0))
    (neoment-room-test-handle-msg room "$w2" "w2" (neoment-room-test-ts 10 0 0))
    (let ((gap (neoment-gap--create :from "g" :to "s" :stop-id "$s"
                                    :ts (neoment-room-test-ts 12 0 0)))
          (later (neoment-gap--create :from "g" :to "s" :stop-id "$w2"
                                      :ts (neoment-room-test-ts 12 0 0)))
          (segment (neoment-segment--create)))
      (setf (neoment-room-gaps room) (list gap later))
      (puthash "$w1" t (neoment-segment-ids segment))
      (puthash "$w2" t (neoment-segment-ids segment))
      (setf (neoment-room-detached room) segment)
      (neoment-room--note-page room nil segment '("$x"))
      (should (= (neoment-gap-ts gap) (neoment-room-test-ts 9 0 0)))
      ;; A gap after the window does not move.
      (should (= (neoment-gap-ts later) (neoment-room-test-ts 12 0 0))))))

(ert-deftest neoment-room-context-request ()
  (neoment-room-test-detached
    (setf (neoment-room-topic room) "")
    (let ((activity (neoment-room-last-activity room)))
      (neoment-room-mark-read "!r:s")
      (setf (neoment-room-read-receipt room)
            (list :event-id "$l2" :ts (neoment-room-test-ts 12 0 0)))
      (should-not (neoment-room-unread-p room))
      (neoment-room-goto-event "!r:s" "$e")
      (let ((request (car (neoment-test-requests-to "/context/"))))
        (should (string-suffix-p "/_matrix/client/v3/rooms/%21r%3As/context/%24e"
                                 (plist-get request :url)))
        (should (equal (plist-get request :query)
                       '((limit . "20") (filter . "{\"lazy_load_members\":true}")))))
      (neoment-room-test-answer-last
       "/context/"
       (neoment-room-test-context
        (neoment-room-test-old "$e" 8 10)
        :before (list (neoment-room-test-old "$b2" 8 5) (neoment-room-test-old "$b1" 8 0))
        :after (list (neoment-test-event "m.room.message" :id "$a1" :sender "@zed:s"
                                         :ts (neoment-room-test-ts 8 20 0 20)
                                         :content '((msgtype . "m.text") (body . "a1"))))
        :state (list (neoment-test-event "m.room.name" :id "$name" :state-key ""
                                         :ts (neoment-room-test-ts 7 0 0 20)
                                         :content '((name . "Old name")))
                     (neoment-test-event "m.room.member" :id "$zed" :sender "@zed:s"
                                         :state-key "@zed:s"
                                         :ts (neoment-room-test-ts 7 0 0 20)
                                         :content '((membership . "join")
                                                    (displayname . "Zed"))))))
      ;; Window order, from a reversed `events_before'.
      (should (equal (neoment-room-test-shown-ids) '("$b1" "$b2" "$e" "$a1")))
      (should (equal (get-text-property (point) 'neoment-message) "$e"))
      ;; Tokens.
      (let ((segment (neoment-room-detached room)))
        (should (equal (neoment-segment-back-token segment) "s1"))
        (should (equal (neoment-segment-forward-token segment) "e1"))
        (should (equal (neoment-segment-anchor segment) "$e")))
      (should (equal (neoment-room-prev-batch room) "t0"))
      ;; Old state does not change the room; its member names a sender.
      (should (equal (neoment-room-name room) "dev"))
      (should (string-prefix-p "dev [older messages;" (neoment-room--header-line)))
      (should (string-search "Zed" (neoment-test-display-current-line-of "a1")))
      ;; No unread change.
      (should (equal (neoment-room-last-activity room) activity))
      (should-not (neoment-room-unread-p room)))))

(defun neoment-test-display-current-line-of (text)
  "Return the line of the current buffer holding TEXT, as a window shows it."
  (save-excursion
    (goto-char (point-min))
    (search-forward text)
    (neoment-test-display-current-line)))

(ert-deftest neoment-room-context-not-found ()
  (pcase-dolist (`(,answer . ,text)
                 '(((:error (:status 404 :errcode "M_NOT_FOUND" :error "Event not found"))
                    . "The message could not be found or you cannot see it")
                   ((:error (:status 403 :errcode "M_FORBIDDEN" :error "Not allowed"))
                    . "The message could not be found or you cannot see it")
                   ((:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too many requests"))
                    . "Error loading the message: Too many requests")))
    (neoment-room-test-detached
      (let ((from (point))
            (text-before (buffer-string)))
        (neoment-room-goto-event "!r:s" "$e")
        (neoment-room-test-answer-last "/context/" answer)
        (should (neoment-test-message-p text))
        (should (= (point) from))
        (should (equal (buffer-string) text-before))
        (should-not (neoment-room-detached room)))))
  ;; Room buffer killed meanwhile: nothing is shown or kept.
  (neoment-room-test-detached
    (neoment-room-test-thread-messages room)
    (let ((thread (generate-new-buffer "neoment-thread-test")))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer thread "!r:s" "$root")
            (neoment-room-goto-event "!r:s" "$e")
            (kill-buffer buffer)
            (should (neoment-room-is-tracked room))
            (setq neoment-test--messages nil)
            (neoment-room-test-answer-last
             "/context/" (neoment-room-test-context (neoment-room-test-old "$e" 8 10)))
            (should-not neoment-test--messages)
            (should-not (neoment-room-get-message room "$e"))
            (should-not (gethash "$e" (neoment-room-events room)))
            (should-not (neoment-room-detached room)))
        (kill-buffer thread)))))

(ert-deftest neoment-room-goto-event ()
  ;; Shown: no request, point after the anchor, the mark where point was.
  (neoment-room-test-detached
    (let ((from (point)))
      (neoment-room-goto-event "!r:s" "$l1")
      (should-not (neoment-test-requests-to "/context/"))
      (should (equal (get-text-property (point) 'neoment-message) "$l1"))
      (should (neoment-room-test-after-anchor-p))
      (should (= (mark t) from))))
  ;; Not loaded: one context request, then point on it.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$old")
    (should (equal (neoment-test-request-urls-to "/context/")
                   '("https://hs.example/_matrix/client/v3/rooms/%21r%3As/context/%24old")))
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$old" 8 0)))
    (should (equal (get-text-property (point) 'neoment-message) "$old"))
    (should (neoment-room-test-after-anchor-p)))
  ;; From a thread buffer: the room buffer is selected.
  (neoment-room-test-detached
    (neoment-room-test-thread-messages room)
    (neoment-room-render-buffer)
    (let ((thread (neoment-room-open-thread-buffer "!r:s" "$root")))
      (unwind-protect
          (progn
            (should (eq (window-buffer) thread))
            (neoment-room-goto-event "!r:s" "$l1")
            (should (eq (window-buffer) buffer))
            (should (equal (get-text-property (point) 'neoment-message) "$l1")))
        (kill-buffer thread))))
  ;; Not joined: the join is offered.
  (neoment-room-test
    (let (offered)
      (cl-letf (((symbol-function 'neoment-room-join-and-goto)
                 (lambda (&rest args) (setq offered args))))
        (neoment-room-goto-event "!other:s" "$e" '("s")))
      (should (equal offered '("!other:s" "$e" ("s")))))))

(defun neoment-test-request-urls-to (path)
  "Return the URLs of the captured requests whose URL holds PATH."
  (mapcar (lambda (r) (plist-get r :url)) (neoment-test-requests-to path)))

(ert-deftest neoment-room-goto-event-in-thread ()
  ;; A reply learned from the window opens its thread; the room buffer
  ;; keeps its view and nothing is applied.
  (neoment-room-test-detached
    (let (opened)
      (cl-letf (((symbol-function 'neoment-room--goto-thread-reply)
                 (lambda (room-id root id &optional _what) (setq opened (list room-id root id)))))
        (neoment-room-goto-event "!r:s" "$t")
        (neoment-room-test-answer-last
         "/context/"
         (neoment-room-test-context
          (neoment-test-event "m.room.message" :id "$t" :ts (neoment-room-test-ts 8 0 0 20)
                              :content '((msgtype . "m.text") (body . "t")
                                         (m.relates_to . ((rel_type . "m.thread")
                                                          (event_id . "$root"))))))))
      (should (equal opened '("!r:s" "$root" "$t")))
      (should-not (neoment-room-detached room))
      (should-not (neoment-room-get-message room "$t"))))
  ;; A known thread reply opens its thread with no request.
  (neoment-room-test-detached
    (neoment-room-test-thread-messages room)
    (let (opened)
      (cl-letf (((symbol-function 'neoment-room--goto-thread-reply)
                 (lambda (room-id root id &optional _what) (setq opened (list room-id root id)))))
        (neoment-room-goto-event "!r:s" "$r1"))
      (should (equal opened '("!r:s" "$root" "$r1")))
      (should-not (neoment-test-requests-to "/context/")))))

(ert-deftest neoment-room-goto-event-not-shown-in-window ()
  ;; A target only live while a window is shown returns to live.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (should (neoment-room-detached room))
    (neoment-room-goto-event "!r:s" "$l1")
    (should-not (neoment-room-detached room))
    (should (= (length (neoment-test-requests-to "/context/")) 1))
    (should (equal (get-text-property (point) 'neoment-message) "$l1")))
  ;; A reaction lands on the next message of the window.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$r")
    (neoment-room-test-answer-last
     "/context/"
     (neoment-room-test-context
      (neoment-test-event "m.reaction" :id "$r" :sender "@bob:s"
                          :ts (neoment-room-test-ts 10 0 0 20)
                          :content '((m.relates_to . ((rel_type . "m.annotation")
                                                      (event_id . "$a") (key . "+")))))
      :before (list (neoment-room-test-old "$a" 9 58))
      :after (list (neoment-room-test-old "$b" 10 3))))
    (should (equal (get-text-property (point) 'neoment-message) "$b"))
    (should (neoment-test-message-p "Found message")))
  ;; A second jump replaces the window.
  (neoment-room-test-detached
    (neoment-room-test-open-window "$a")
    (neoment-room-goto-event "!r:s" "$b")
    (should (= (length (neoment-test-requests-to "/context/")) 2))
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-page-msg
                                             "$b" (neoment-room-test-ts 8 0 0 10))))
    (should-not (neoment-room-get-message room "$a"))
    (should-not (neoment-room-get-message room "$w1"))
    (should (equal (neoment-room-test-shown-ids) '("$b")))
    (should (equal (neoment-segment-anchor (neoment-room-detached room)) "$b"))))

(ert-deftest neoment-room-detached-view ()
  ;; Live messages are hidden, and sync does not move point.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (should (equal (neoment-room-test-shown-ids) '("$w1" "$e" "$w2")))
    (let ((pos (point)))
      (neoment-room-test-handle-msg room "$n" "new" (neoment-room-test-ts 13 0 0))
      (neoment-room-render-buffer)
      (should-not (member "$n" (neoment-room-test-shown-ids)))
      (should (= (point) pos))))
  ;; A thread buffer still shows its root and replies.
  (neoment-room-test-detached
    (neoment-room-test-thread-messages room)
    (neoment-room-test-open-window)
    (should (neoment-room-test-ids-in (neoment-room-test-plain "!r:s" "$root")
                                      "root" "first reply" "second reply"))))

(ert-deftest neoment-room-detached-header ()
  (neoment-room-test-detached
    (should (equal (neoment-room--header-line) "dev"))
    (neoment-room-test-open-window)
    (should (equal (neoment-room--header-line) "dev [older messages; . for the latest]"))
    (setf (neoment-room-topic room) "Daily chat")
    (should (equal (neoment-room--header-line)
                   "dev - Daily chat [older messages; . for the latest]"))
    ;; A rebound key.
    (unwind-protect
        (progn
          (keymap-set neoment-room-mode-map "C-c l" #'neoment-room-goto-live)
          (keymap-unset neoment-room-mode-map "." t)
          (should (string-suffix-p "[older messages; C-c l for the latest]"
                                   (neoment-room--header-line))))
      (keymap-unset neoment-room-mode-map "C-c l" t)
      (keymap-set neoment-room-mode-map "." #'neoment-room-goto-live))))

(ert-deftest neoment-room-newer-messages-line ()
  (neoment-room-test-detached
    ;; Not in the live view.
    (should-not (text-property-any (point-min) (point-max) 'neoment-newer t))
    (neoment-room-test-open-window)
    (goto-char (point-max))
    (should (equal (neoment-test-display-current-line)
                   (concat "Newer messages are not shown. Press RET here or > to"
                           " load them, or . for the latest.")))
    ;; Not copied with the messages.
    (should-not (string-search "Newer messages"
                               (filter-buffer-substring (point-min) (point-max))))
    ;; Not a message for n.
    (goto-char (neoment-room--shown-message-position "$w2"))
    (neoment-room-next-message)
    (should (neoment-test-message-p "No more messages in this direction"))
    ;; RET loads the newer messages.
    (goto-char (point-max))
    (forward-line 0)
    (call-interactively (key-binding (kbd "RET")))
    (let ((request (car (neoment-test-requests-to "/messages"))))
      (should (equal (plist-get request :query)
                     '((limit . "20") (dir . "f") (from . "e1")))))
    ;; A rebound key is named.
    (unwind-protect
        (progn
          (keymap-set neoment-room-mode-map "C-c n" #'neoment-room-load-newer)
          (keymap-unset neoment-room-mode-map ">" t)
          (should (string-search "or C-c n to load them"
                                 (car (neoment-room--newer-line)))))
      (keymap-unset neoment-room-mode-map "C-c n" t)
      (keymap-set neoment-room-mode-map ">" #'neoment-room-load-newer))))

(ert-deftest neoment-room-detached-tail-lines ()
  ;; No typing line in a window; it comes back in the live view.
  (neoment-room-test-detached
    (setf (neoment-room-typing room) '("@alice:s"))
    (neoment-room-render-buffer)
    (should (string-search "Typing: Alice" (buffer-string)))
    (neoment-room-test-open-window)
    (should-not (string-search "Typing:" (buffer-string)))
    (neoment-room-goto-live)
    (should (string-search "Typing: Alice" (buffer-string))))
  ;; The predecessor line once the window reached the room's start.
  (neoment-room-test-detached
    (setf (neoment-room-predecessor room) '(:room-id "!old:s"))
    (neoment-room-test-open-window)
    (should-not (string-search "continues an older room" (buffer-string)))
    (neoment-room-load-previous)
    (neoment-room-test-answer-last "/messages" '(:ok ((chunk . ()))))
    (should (eq (neoment-segment-back-token (neoment-room-detached room)) 'end))
    (should (string-search "continues an older room" (buffer-string)))))

(ert-deftest neoment-room-detached-unread-marker-and-receipts ()
  ;; A receipt newer than the window has no line there.
  (neoment-room-test-detached
    (neoment-room-test-receipt room "@bob:s" "$l2" (neoment-room-test-ts 12 0 0))
    (neoment-room-render-buffer)
    (should (neoment-room-test-receipt-lines "!r:s"))
    (neoment-room-test-open-window)
    (should-not (neoment-room-test-receipt-lines "!r:s"))
    ;; One on a window message is shown.
    (neoment-room-test-receipt room "@bob:s" "$e" (neoment-room-test-ts 12 0 0))
    (should (equal (neoment-room-test-receipt-lines "!r:s") '("Read by Bob"))))
  ;; The marker right after a fully read event of the window, and none
  ;; for a fully read event outside it.
  (neoment-room-test-detached
    (setf (neoment-room-fully-read room) "$l1")
    (neoment-room-test-open-window)
    (should-not (string-search "New messages" (neoment-room-test-plain "!r:s")))
    (setf (neoment-room-fully-read room) "$w1")
    (should (neoment-room-test-marker-between "!r:s" "$w1" "$e"))))

(ert-deftest neoment-room-detached-history-pagination ()
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (let ((pos (point)))
      (neoment-room-load-previous)
      (let ((request (car (neoment-test-requests-to "/messages"))))
        (should (equal (plist-get request :query)
                       '((limit . "20") (dir . "b") (from . "s1")))))
      (should (neoment-test-message-p "Loading more messages..."))
      (neoment-room-test-answer-last
       "/messages" `(:ok ((end . "s2") (chunk . (,(neoment-room-test-old "$o" 7 0))))))
      (should (equal (neoment-room-test-shown-ids) '("$o" "$w1" "$e" "$w2")))
      (ignore pos)
      (should (equal (get-text-property (point) 'neoment-message) "$e"))
      (should (equal (neoment-segment-back-token (neoment-room-detached room)) "s2"))
      (should (equal (neoment-room-prev-batch room) "t0"))
      (should (neoment-test-message-p "Messages loaded"))
      ;; The start of the room.
      (neoment-room-load-previous)
      (neoment-room-test-answer-last
       "/messages" `(:ok ((chunk . (,(neoment-room-test-old "$first" 6 0))))))
      (should (eq (neoment-segment-back-token (neoment-room-detached room)) 'end))
      (let ((count (length neoment-test--requests)))
        (neoment-room-load-previous)
        (should (neoment-test-message-p "No more messages to load"))
        (should (= (length neoment-test--requests) count))))))

(ert-deftest neoment-room-detached-forward-pagination ()
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (let ((pos (point)))
      (call-interactively (keymap-lookup neoment-room-mode-map ">"))
      (should (equal (plist-get (car (neoment-test-requests-to "/messages")) :query)
                     '((limit . "20") (dir . "f") (from . "e1"))))
      (should (neoment-test-message-p "Loading newer messages..."))
      ;; Already loading.
      (neoment-room-load-newer)
      (should (neoment-test-message-p "Already loading"))
      (should (= (length (neoment-test-requests-to "/messages")) 1))
      (neoment-room-test-answer-last
       "/messages" `(:ok ((end . "e2") (chunk . (,(neoment-room-test-old "$n1" 9 0))))))
      (should (equal (neoment-room-test-shown-ids) '("$w1" "$e" "$w2" "$n1")))
      (should (= (point) pos))
      (should (equal (neoment-segment-forward-token (neoment-room-detached room)) "e2"))
      ;; An empty page with a new token fetches the next one.
      (neoment-room-load-newer)
      (neoment-room-test-answer-last "/messages" '(:ok ((end . "e3") (chunk . ()))))
      (should (= (length (neoment-test-requests-to "/messages")) 3))
      (should (equal (alist-get 'from (plist-get (car (last (neoment-test-requests-to
                                                              "/messages")))
                                                 :query))
                     "e3"))
      ;; An empty page with the same token is the live end.
      (neoment-room-test-answer-last "/messages" '(:ok ((end . "e3") (chunk . ()))))
      (should-not (neoment-room-detached room))
      (should (member "$l2" (neoment-room-test-shown-ids)))))
  ;; A failure keeps the window.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (neoment-room-load-newer)
    (neoment-room-test-answer-last
     "/messages" '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too many requests")))
    (should (neoment-test-message-p "Error loading newer messages: Too many requests"))
    (should (equal (neoment-room-test-shown-ids) '("$w1" "$e" "$w2")))
    ;; The page can be asked for again.
    (neoment-room-load-newer)
    (should (= (length (neoment-test-requests-to "/messages")) 2))))

(ert-deftest neoment-room-detached-joins-live ()
  ;; A newer page without `end' reaches the live end: point stays.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (goto-char (neoment-room--shown-message-position "$w2"))
    (neoment-room-load-newer)
    (neoment-room-test-answer-last
     "/messages" `(:ok ((chunk . (,(neoment-room-test-old "$m" 9 0))))))
    (should-not (neoment-room-detached room))
    (should (equal (neoment-room-test-shown-ids) '("$w1" "$e" "$w2" "$m" "$l1" "$l2")))
    (should (equal (get-text-property (point) 'neoment-message) "$w2"))
    (should (equal (neoment-room--header-line) "dev"))
    (should-not (text-property-any (point-min) (point-max) 'neoment-newer t)))
  ;; A window loaded next to live messages is the live timeline.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$e")
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context
                  (neoment-room-test-page-msg "$e" (neoment-room-test-ts 10 0 0))
                  :after (list (neoment-test-event
                                "m.room.message" :id "$l1" :sender "@bob:s"
                                :ts (neoment-room-test-ts 11 0 0)
                                :content '((msgtype . "m.text") (body . "live one"))))))
    (should-not (neoment-room-detached room))
    (should (equal (neoment-room-test-shown-ids) '("$e" "$l1" "$l2")))
    (should (equal (get-text-property (point) 'neoment-message) "$e"))
    (should-not (text-property-any (point-min) (point-max) 'neoment-newer t))))

(ert-deftest neoment-room-goto-live ()
  ;; Back from the window of a replied message: point at the end, the
  ;; mark on the reply.
  (neoment-room-test-detached
    (neoment-room-test-handle-msg room "$reply" "the reply" (neoment-room-test-ts 12 30 0))
    (setf (neoment-message-replying-to (neoment-room-get-message room "$reply"))
          (neoment-message--create :id "$e" :sender "@alice:s" :content "e"))
    (neoment-room-render-buffer)
    (goto-char (neoment-room--shown-message-position "$reply"))
    (neoment-room-goto-replied)
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$e" 8 10)))
    (should (equal (get-text-property (point) 'neoment-message) "$e"))
    (call-interactively (keymap-lookup neoment-room-mode-map "."))
    (should-not (neoment-room-detached room))
    (should (= (point) (point-max)))
    (should (member "$l2" (neoment-room-test-shown-ids)))
    (goto-char (mark t))
    (should (equal (get-text-property (point) 'neoment-message) "$reply"))
    (should (neoment-room-test-after-anchor-p)))
  ;; Already live: only to the end.
  (neoment-room-test-detached
    (goto-char (point-min))
    (let ((count (length neoment-test--requests)))
      (neoment-room-goto-live)
      (should (= (point) (point-max)))
      (should (= (length neoment-test--requests) count)))))

(ert-deftest neoment-room-drop-window ()
  ;; The window is forgotten, and going there again asks again.
  (neoment-room-test-detached
    (neoment-room-test-open-window "$old")
    (neoment-room-goto-live)
    (should-not (neoment-room-get-message room "$old"))
    (should-not (gethash "$old" (neoment-room-events room)))
    (should-not (gethash "$w1" (neoment-room-events room)))
    (neoment-room-goto-event "!r:s" "$old")
    (should (= (length (neoment-test-requests-to "/context/")) 2))
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$old" 8 10)))
    (should (equal (get-text-property (point) 'neoment-message) "$old")))
  ;; A message the live timeline holds too stays.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$e")
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context
                  (neoment-room-test-page-msg "$e" (neoment-room-test-ts 10 0 0))
                  :after (list (neoment-test-event
                                "m.room.message" :id "$l1" :sender "@bob:s"
                                :ts (neoment-room-test-ts 11 0 0)
                                :content '((msgtype . "m.text") (body . "live one"))))))
    (neoment-room-goto-live)
    (should (member "$l1" (neoment-room-test-shown-ids))))
  ;; A live reaction on a dropped message comes back with it.
  (neoment-room-test-detached
    (neoment-room-test-open-window "$old")
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$re" :sender "@bob:s"
                              :ts (neoment-room-test-ts 13 0 0)
                              :content '((m.relates_to . ((rel_type . "m.annotation")
                                                          (event_id . "$old")
                                                          (key . "+"))))))
    (should (neoment-message-reactions (neoment-room-get-message room "$old")))
    (neoment-room-goto-live)
    (should (gethash "$old" (neoment-room-pending-events room)))
    (neoment-room-test-open-window "$old")
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$old"))
                   '(("+" ("$re" . "@bob:s"))))))
  ;; A reply of an open thread stays, in its thread buffer only.
  (neoment-room-test-detached
    (let ((thread (generate-new-buffer "neoment-thread-test")))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer thread "!r:s" "$root")
            (neoment-room-goto-event "!r:s" "$root")
            (neoment-room-test-answer-last
             "/context/"
             (neoment-room-test-context
              (neoment-room-test-old "$root" 8 0)
              :after (list (neoment-test-event
                            "m.room.message" :id "$tr" :ts (neoment-room-test-ts 8 5 0 20)
                            :content '((msgtype . "m.text") (body . "thread reply")
                                       (m.relates_to . ((rel_type . "m.thread")
                                                        (event_id . "$root"))))))))
            (neoment-room-goto-live)
            (should (neoment-message-thread-only (neoment-room-get-message room "$tr")))
            (should (neoment-message-thread-only (neoment-room-get-message room "$root")))
            (should-not (string-search "thread reply" (neoment-room-test-plain "!r:s")))
            (should (string-search "thread reply" (neoment-room-test-plain "!r:s" "$root"))))
        (kill-buffer thread))))
  ;; Reply quotes of shown messages keep their text.
  (neoment-room-test-detached
    (neoment-room-test-open-window "$old")
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$q" :sender "@bob:s"
                              :ts (neoment-room-test-ts 13 0 0)
                              :content '((msgtype . "m.text") (body . "quoting")
                                         (m.relates_to . ((m.in_reply_to
                                                           . ((event_id . "$old"))))))))
    (neoment-room-goto-live)
    (should (string-search "┃ $old" (neoment-room-test-plain "!r:s"))))
  ;; Killing the room buffer drops the window.
  (neoment-room-test-detached
    (neoment-room-test-thread-messages room)
    (let ((thread (generate-new-buffer "neoment-thread-test")))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer thread "!r:s" "$root")
            (neoment-room-test-open-window "$old")
            (cl-letf (((symbol-function 'neoment-rooms-refresh) #'ignore))
              (kill-buffer buffer))
            (should (neoment-room-is-tracked room))
            (should-not (neoment-room-detached room))
            (should-not (neoment-room-get-message room "$old")))
        (kill-buffer thread)))))

(defun neoment-room-test-old-reaction (id target h m)
  "Return a reaction ID of Bob on TARGET, of 20 November at H:M."
  (neoment-test-event "m.reaction" :id id :sender "@bob:s"
                      :ts (neoment-room-test-ts h m 0 20)
                      :content `((m.relates_to . ((rel_type . "m.annotation")
                                                  (event_id . ,target)
                                                  (key . "+"))))))

(ert-deftest neoment-room-drop-window-kept-relations ()
  ;; A reaction of the window on a thread root that stays is not live.
  (neoment-room-test-detached
    (let ((thread (generate-new-buffer "neoment-thread-test")))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer thread "!r:s" "$root")
            (neoment-room-goto-event "!r:s" "$root")
            (neoment-room-test-answer-last
             "/context/"
             (neoment-room-test-context
              (neoment-room-test-old "$root" 8 0)
              :after (list (neoment-room-test-old-reaction "$rx" "$root" 8 5)
                           (neoment-room-test-old "$w9" 8 10))))
            (neoment-room-goto-live)
            (should (neoment-message-thread-only (neoment-room-get-message room "$root")))
            (should (gethash "$rx" (neoment-room-events room)))
            ;; Still applied once.
            (should (equal (neoment-message-reactions (neoment-room-get-message room "$root"))
                           '(("+" ("$rx" . "@bob:s")))))
            ;; Going to the reaction loads its window.
            (neoment-room-goto-event "!r:s" "$rx")
            (should (= (length (neoment-test-requests-to "/context/")) 2))
            ;; A window holding the reaction and the root stays detached.
            (neoment-room-goto-event "!r:s" "$w9")
            (should (= (length (neoment-test-requests-to "/context/")) 3))
            (neoment-room-test-answer-last
             "/context/"
             (neoment-room-test-context
              (neoment-room-test-old "$w9" 8 10)
              :before (list (neoment-room-test-old-reaction "$rx" "$root" 8 5)
                            (neoment-room-test-old "$root" 8 0))))
            (should (neoment-room-detached room))
            (should (equal (neoment-room-test-shown-ids) '("$root" "$w9")))
            (should (equal (neoment-message-reactions (neoment-room-get-message room "$root"))
                           '(("+" ("$rx" . "@bob:s"))))))
        (kill-buffer thread)))))

(ert-deftest neoment-room-late-window-ignored ()
  ;; Returning to live before the window arrives.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$old")
    (neoment-room-goto-live)
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$old" 8 10)))
    (should-not (neoment-room-detached room))
    (should-not (neoment-room-get-message room "$old"))
    (should (equal (neoment-room-test-shown-ids) '("$l1" "$l2"))))
  ;; Returning to live from a window before the next one arrives.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (neoment-room-goto-event "!r:s" "$old")
    (neoment-room-goto-live)
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$old" 8 30)))
    (should-not (neoment-room-detached room))
    (should-not (member "$old" (neoment-room-test-shown-ids))))
  ;; Sending a message before the window arrives.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$old")
    (neoment-test-send "hello there")
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$old" 8 10)))
    (should-not (neoment-room-detached room))
    (should-not (neoment-room-get-message room "$old")))
  ;; Going to a shown message before the window arrives.
  (neoment-room-test-detached
    (neoment-room-goto-event "!r:s" "$old")
    (neoment-room-goto-event "!r:s" "$l1")
    (should (= (length (neoment-test-requests-to "/context/")) 1))
    (neoment-room-test-answer-last
     "/context/" (neoment-room-test-context (neoment-room-test-old "$old" 8 10)))
    (should-not (neoment-room-detached room))
    (should (equal (get-text-property (point) 'neoment-message) "$l1"))))

(ert-deftest neoment-room-detached-read-marking ()
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (setq neoment-test--requests nil)
    ;; A new unread message by sync while a window is read.
    (neoment-room-test-handle-msg room "$n" "new" (neoment-room-test-ts 13 0 0))
    (setf (neoment-room-unread room) t)
    (neoment-room-render-buffer)
    (neoment-room--on-window-change)
    (should-not (neoment-room-test-read-markers-requests))
    (should-not (neoment-test-requests-to "m.marked_unread"))
    (should (neoment-room-unread-p room))
    ;; Back to live: read markers are sent.
    (neoment-room-goto-live)
    (should (neoment-room-test-read-markers-requests))
    (should (neoment-test-requests-to "m.marked_unread")))
  ;; m still sets the marker in a window.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (setq neoment-test--requests nil)
    (goto-char (neoment-room--shown-message-position "$e"))
    (neoment-room-set-read-marker)
    (should (= (length (neoment-room-test-read-markers-requests)) 1)))
  ;; A thread buffer still sends its threaded receipt.
  (neoment-room-test-detached
    (neoment-room-test-thread-messages room)
    (neoment-room-test-open-window)
    (neoment-room-test-thread
      (neoment-room-render-buffer)
      (should (neoment-room-test-receipt-requests)))))

(ert-deftest neoment-room-detached-sending ()
  ;; A message sent returns to the live view, its echo at the end.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (neoment-test-send "hello there")
    (should-not (neoment-room-detached room))
    (should (string-search "hello there" (buffer-string)))
    (should (= (point) (point-max))))
  ;; A thread message keeps the window.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (neoment-test-send "in thread" :thread-root-id "$root")
    (should (neoment-room-detached room)))
  ;; A reaction keeps the window.
  (neoment-room-test-detached
    (neoment-room-test-open-window)
    (neoment-room-react (neoment-room-get-message room "$e") "+")
    (should (neoment-room-detached room)))
  ;; A sticker returns to the live view, unless in a thread.
  (neoment-room-test-detached
    (require 'neoment-compose)
    (neoment-room-test-open-window)
    (neoment-compose-send-sticker "!r:s" '(:url "mxc://s/st" :body "cat")
                                  :thread-root-id "$root")
    (should (neoment-room-detached room))
    (neoment-compose-send-sticker "!r:s" '(:url "mxc://s/st" :body "cat"))
    (should-not (neoment-room-detached room))
    (should (= (point) (point-max)))
    (should (= (length (neoment-test-requests-to "m.sticker")) 2))))

(ert-deftest neoment-room-detached-keys ()
  ;; > in the live view moves to the end and sends nothing.
  (neoment-room-test-detached
    (goto-char (point-min))
    (let ((count (length neoment-test--requests)))
      (call-interactively (keymap-lookup neoment-room-mode-map ">"))
      (should (= (point) (point-max)))
      (should (= (length neoment-test--requests) count))))
  (should (eq (keymap-lookup neoment-room-mode-map ">") 'neoment-room-load-newer))
  (should (eq (keymap-lookup neoment-room-mode-map ".") 'neoment-room-goto-live))
  (should (memq 'neoment-room-load-newer
                (flatten-tree (transient-get-suffix 'neoment-room-menu ">"))))
  (should (memq 'neoment-room--detached-p
                (flatten-tree (transient-get-suffix 'neoment-room-menu ">"))))
  (should (memq 'neoment-room-goto-live
                (flatten-tree (transient-get-suffix 'neoment-room-menu "."))))
  ;; The inapt predicate follows the view.
  (neoment-room-test-detached
    (should-not (neoment-room--detached-p))
    (neoment-room-test-open-window)
    (should (neoment-room--detached-p))))

;; Keyboard-only walkthrough: R on a reply with an old parent, P, > until
;; the window joins the live timeline, ., and o on a permalink.
(ert-deftest neoment-room-detached-walkthrough ()
  (neoment-room-test-detached
    (neoment-room-test-handle-msg room "$reply" "the reply" (neoment-room-test-ts 12 30 0))
    (setf (neoment-message-replying-to (neoment-room-get-message room "$reply"))
          (neoment-message--create :id "$e" :sender "@alice:s" :content "e"))
    (neoment-room-render-buffer)
    (goto-char (neoment-room--shown-message-position "$reply"))
    (cl-flet ((press (key) (call-interactively (keymap-lookup neoment-room-mode-map key))))
      (press "R")
      (neoment-room-test-answer-last
       "/context/" (neoment-room-test-context (neoment-room-test-old "$e" 8 10)))
      (should (neoment-room-detached room))
      (press "P")
      (neoment-room-test-answer-last
       "/messages" `(:ok ((end . "s2") (chunk . (,(neoment-room-test-old "$o" 7 0))))))
      (press ">")
      (neoment-room-test-answer-last
       "/messages" `(:ok ((end . "e2") (chunk . (,(neoment-room-test-old "$n1" 9 0))))))
      (should (neoment-room-detached room))
      (press ">")
      (neoment-room-test-answer-last
       "/messages" `(:ok ((chunk . (,(neoment-room-test-old "$n2" 10 0))))))
      (should-not (neoment-room-detached room))
      (should (equal (get-text-property (point) 'neoment-message) "$e"))
      ;; Joined: . only goes to the end.
      (press ".")
      (should (= (point) (point-max)))
      ;; R again, then . sets the mark on the reply.
      (goto-char (neoment-room--shown-message-position "$reply"))
      (neoment-room-test-handle-msg room "$r2" "second" (neoment-room-test-ts 12 40 0))
      (setf (neoment-message-replying-to (neoment-room-get-message room "$r2"))
            (neoment-message--create :id "$far" :sender "@alice:s" :content "far"))
      (neoment-room-render-buffer)
      (goto-char (neoment-room--shown-message-position "$r2"))
      (press "R")
      (neoment-room-test-answer-last
       "/context/" (neoment-room-test-context (neoment-room-test-old "$far" 1 0)))
      (should (neoment-room-detached room))
      (press ".")
      (should-not (neoment-room-detached room))
      (should (= (point) (point-max)))
      (goto-char (mark t))
      (should (equal (get-text-property (point) 'neoment-message) "$r2"))
      ;; o on a permalink to the old parent.
      (require 'neoment-permalink)
      (let ((inhibit-read-only t))
        (goto-char (point-max))
        (insert (propertize "link" 'neoment-link
                            "https://matrix.to/#/!r:s/%24far?via=s")))
      (backward-char 2)
      (cl-letf (((symbol-function 'browse-url) (lambda (&rest _) (error "Browser opened"))))
        (press "o"))
      (neoment-room-test-answer-last
       "/context/" (neoment-room-test-context (neoment-room-test-old "$far" 1 0)))
      (should (neoment-room-detached room))
      (should (equal (get-text-property (point) 'neoment-message) "$far"))
      (press ".")
      (should-not (neoment-room-detached room))
      (goto-char (mark t))
      (should (equal (get-text-property (point) 'neoment-message) "$r2")))))

(provide 'neoment-room-test)
;;; neoment-room-test.el ends here
