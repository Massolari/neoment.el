;;; neoment-actions-test.el --- Tests for message actions  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 7 of the port: navigation, compose entry points, threads,
;; reactions, redaction, read marker, forward, raw events, going to the
;; replied message, leaving and joining rooms, and the key bindings.

;;; Code:

(require 'test-helper)
(require 'neoment-room)
(require 'neoment-compose)
(require 'neoment-emoji)

(defvar neoment-actions-test--http nil
  "Current HTTP handler of the action tests.")

(defmacro neoment-actions-test (&rest body)
  "Run BODY in a rendered buffer for room `room' (!r:s, \"dev\").
HTTP requests are answered by `neoment-actions-test--http'."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-room-time-zone "UTC0")
             (neoment-icons neoment-default-icons)
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
             (neoment-client-room-changed-functions nil)
             (neoment-actions-test--http (lambda (_) '(:ok ((event_id . "$new"))))))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-encryption room) 'unencrypted)
           (setf (neoment-room-name room) "dev")
           (puthash "@me:s" t (neoment-room-members room))
           (neoment-room-set-tracked room t)
           (dolist (u '(("@alice:s" . "Alice") ("@bob:s" . "Bob") ("@me:s" . "Me")))
             (neoment-test-set-member-name "!r:s" (car u) (cdr u)))
           (neoment-test-with-http (lambda (args) (funcall neoment-actions-test--http args))
             (save-window-excursion
               (let ((buffer (generate-new-buffer "neoment-actions-test")))
                 (unwind-protect
                     (progn
                       (neoment-room--setup-buffer buffer "!r:s")
                       (switch-to-buffer buffer)
                       (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
                         ,@body))
                   (when (buffer-live-p buffer) (kill-buffer buffer)))))))))))

(defun neoment-actions-test-msg (id sender content minute &rest props)
  "Add message ID by SENDER with CONTENT at 09:MINUTE, with PROPS."
  (let ((m (apply #'neoment-message--create :id id :sender sender :content content
                  :timestamp (* 1000 (+ 1795424400 (* 60 minute))) props)))
    (puthash id m (neoment-room-messages (neoment-get-room "!r:s")))
    m))

(defun neoment-actions-test-render ()
  "Render the current room buffer."
  (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
    (neoment-room-render-buffer)))

(defun neoment-actions-test-goto (text)
  "Move to the line containing TEXT."
  (goto-char (point-min))
  (search-forward text)
  (forward-line 0))

(defun neoment-actions-test-standard ()
  "Add Alice's, a state and Bob's messages and render."
  (neoment-actions-test-msg "$a" "@alice:s" "hello" 0 :reactions '(("👍" ("$re" . "@me:s"))))
  (neoment-actions-test-msg "$j" "@carol:s" "Membership: Carol joined the room" 1 :is-state t)
  (neoment-actions-test-msg "$b" "@bob:s" "line1\nline2" 2
                            :replying-to (neoment-message--create :id "$a" :sender "@alice:s"
                                                                  :content "hello"))
  (neoment-actions-test-msg "$m" "@me:s" "mine" 3)
  (neoment-actions-test-render))

;;;; 7.1 Lookup and navigation

(defun neoment-actions-test-after-anchor-p ()
  "Return non-nil when point is just past the margin anchor of its line.
The anchor is shown in the margin, so the cursor is on the first
content character and the next `forward-char' moves it."
  (and (= (point) (1+ (line-beginning-position)))
       (get-text-property (line-beginning-position) 'neoment-decoration)
       (not (get-text-property (point) 'neoment-decoration))))

(ert-deftest neoment-actions-navigation ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (should (equal (neoment-message-id (neoment-room-message-at-point)) "$a"))
    (neoment-room-next-message)
    (should (neoment-actions-test-after-anchor-p))
    (should (string-match-p " Bob ┃ Alice:\\'" (neoment-test-display-current-line)))
    (neoment-room-next-message)
    (should (neoment-actions-test-after-anchor-p))
    (should (string-match-p " Me mine\\'" (neoment-test-display-current-line)))
    ;; A re-render keeps point past the anchor.
    (neoment-room-render-buffer)
    (should (neoment-actions-test-after-anchor-p))
    (should (string-match-p " Me mine\\'" (neoment-test-display-current-line)))
    (neoment-room-next-message)
    (should (neoment-test-message-p "No more messages in this direction"))
    (neoment-room-previous-message)
    (should (neoment-actions-test-after-anchor-p))
    (should (string-match-p " Bob ┃ Alice:\\'" (neoment-test-display-current-line)))
    (neoment-room-previous-message)
    (should (neoment-actions-test-after-anchor-p))
    (should (string-match-p " Alice hello\\'" (neoment-test-display-current-line)))
    ;; Date separator line has no message.
    (goto-char (point-min))
    (should-not (neoment-room-message-at-point))
    (should (neoment-test-message-p "No message under the cursor"))))

;;;; 7.2 Entry points

(ert-deftest neoment-actions-compose-entry-points ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (room-id &rest args) (push (cons room-id args) opened))))
        (neoment-actions-test-goto "hello")
        (neoment-room-edit)
        (should (neoment-test-message-p "You can only edit your own messages"))
        (neoment-room-reply)
        (should (eq (plist-get (plist-get (cdar opened) :relation) :type) 'reply))
        (neoment-actions-test-goto "mine")
        (neoment-room-edit)
        (should (eq (plist-get (plist-get (cdar opened) :relation) :type) 'replace))
        (neoment-room-compose)
        (should (equal (car opened) '("!r:s" :thread-root-id nil)))
        ;; t on a message outside a thread starts one.
        (neoment-room-open-thread)
        (should (equal (car opened) '("!r:s" :thread-root-id "$m")))))
    (should (equal (neoment-compose-buffer-name "!r:s" "$m")
                   "*neoment-compose: Sending to thread in dev*"))))

(ert-deftest neoment-actions-open-thread-buffer ()
  (neoment-actions-test
    (neoment-actions-test-msg "$root" "@alice:s" "root" 0 :thread-replies-count 1)
    (neoment-actions-test-msg "$t1" "@bob:s" "in thread" 1 :thread-root-id "$root")
    (neoment-actions-test-render)
    (neoment-actions-test-goto "root")
    (let ((thread (progn (neoment-room-open-thread) (current-buffer))))
      (unwind-protect
          (progn
            (should (equal (buffer-name thread) "*neoment-thread: Alice in dev*"))
            (should (equal neoment--thread-root-id "$root"))
            (should (equal (buffer-string) "Loading thread..."))
            (neoment-actions-test-render)
            (should (string-search "in thread" (buffer-string))))
        (kill-buffer thread)))))

;;;; 7.3 Reactions

(ert-deftest neoment-actions-reactions ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    ;; Existing own reaction: redacted.
    (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) (car (rassoc "👍" (neoment-emoji-list))))))
      (neoment-room-react-emoji))
    (let ((req (car neoment-test--requests)))
      (should (eq (plist-get req :method) 'put))
      (should (string-match-p "/redact/%24re/neoment-el-" (plist-get req :url))))
    ;; New reaction on the effective id.
    (neoment-actions-test-goto "hello")
    (setf (neoment-message-edit-data (neoment-room-get-message room "$a")) '(:id "$a" :timestamp 9))
    (setf (neoment-message-id (neoment-room-get-message room "$a")) "$edit")
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "lol")))
      (neoment-room-react-text))
    (let ((req (cadr neoment-test--requests)))
      (should (string-match-p "/send/m.reaction/" (plist-get req :url)))
      (should (equal (plist-get req :json)
                     '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$a") (key . "lol")))))))))

(defun neoment-actions-test-press-ret ()
  "Run the command RET is bound to at point.  Return the compose calls."
  (let ((opened nil))
    (cl-letf (((symbol-function 'neoment-compose-open)
               (lambda (&rest args) (push args opened))))
      (call-interactively (key-binding (kbd "RET"))))
    opened))

(ert-deftest neoment-actions-toggle-reaction-at-point ()
  (neoment-actions-test
    (neoment-actions-test-msg "$a" "@alice:s" "hello" 0
                              :reactions '(("👍" ("$re" . "@me:s"))
                                           ("mxc://s/a" ("$rc" . "@bob:s")))
                              :reaction-shortcodes '(("mxc://s/a" . ":party:")))
    (neoment-actions-test-render)
    ;; Join a custom reaction.
    (goto-char (point-min))
    (search-forward ":party:")
    (backward-char 2)
    (should (eq (key-binding (kbd "RET")) #'neoment-room-toggle-reaction-at-point))
    (should (eq (key-binding [mouse-1]) #'neoment-room-toggle-reaction-at-point))
    (should-not (neoment-actions-test-press-ret))
    (let ((req (car (last neoment-test--requests))))
      (should (string-match-p "/send/m.reaction/" (plist-get req :url)))
      (should (equal (plist-get req :json)
                     '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$a")
                                        (key . "mxc://s/a")))
                       (shortcode . ":party:")
                       (com.beeper.reaction.shortcode . ":party:")))))
    ;; Leave a reaction: RET on the count part of the 👍 bubble too.
    (goto-char (point-min))
    (search-forward "👍")
    (backward-char 1)
    (should-not (neoment-actions-test-press-ret))
    (let ((req (car (last neoment-test--requests))))
      (should (eq (plist-get req :method) 'put))
      (should (string-match-p "/redact/%24re/neoment-el-" (plist-get req :url))))
    ;; RET off a bubble opens the compose buffer as before.
    (let ((count (length neoment-test--requests)))
      (neoment-actions-test-goto "hello")
      (should (eq (key-binding (kbd "RET")) #'neoment-room-compose))
      (should (equal (neoment-actions-test-press-ret) '(("!r:s" :thread-root-id nil))))
      (should (= (length neoment-test--requests) count)))))

(ert-deftest neoment-actions-reaction-keymap-edges ()
  "The bubble keymap covers each bubble's characters and nothing past them."
  (neoment-actions-test
    (neoment-actions-test-msg "$a" "@alice:s" "hello" 0
                              :reactions '(("👍" ("$re" . "@me:s"))
                                           ("😀" ("$rg" . "@bob:s"))))
    (neoment-actions-test-render)
    (goto-char (point-min))
    (search-forward "👍")
    ;; Every character of every bubble, the first ones included.
    (let ((pos (line-beginning-position)))
      (while (< pos (line-end-position))
        (when (get-text-property pos 'neoment-reaction)
          (goto-char pos)
          (should (eq (key-binding (kbd "RET")) #'neoment-room-toggle-reaction-at-point)))
        (setq pos (1+ pos))))
    ;; At the end of the reaction line RET opens the compose buffer.
    (end-of-line)
    (should-not (get-text-property (point) 'neoment-reaction))
    (should (eq (key-binding (kbd "RET")) #'neoment-room-compose))
    (let ((count (length neoment-test--requests)))
      (should (equal (neoment-actions-test-press-ret) '(("!r:s" :thread-root-id nil))))
      (should (= (length neoment-test--requests) count)))))

(ert-deftest neoment-actions-reaction-shortcode-sent ()
  (neoment-actions-test
    (let ((m (neoment-actions-test-msg "$a" "@alice:s" "hello" 0
                                       :reaction-shortcodes '(("mxc://s/a" . ":party:")
                                                              ("mxc://s/b" . "x")))))
      (neoment-actions-test-render)
      ;; An emoji carries no shortcode.
      (neoment-room-react m "👍")
      (should (equal (plist-get (car (last neoment-test--requests)) :json)
                     '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$a")
                                        (key . "👍"))))))
      ;; Nor does an mxc key without a recorded shortcode.
      (neoment-room-react m "mxc://s/c")
      (should (equal (plist-get (car (last neoment-test--requests)) :json)
                     '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$a")
                                        (key . "mxc://s/c"))))))
      (neoment-room-react m "mxc://s/a")
      (should (equal (plist-get (car (last neoment-test--requests)) :json)
                     '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$a")
                                        (key . "mxc://s/a")))
                       (shortcode . ":party:")
                       (com.beeper.reaction.shortcode . ":party:")))))))

(ert-deftest neoment-actions-emoji-table ()
  (let ((neoment-emoji--table nil))
    (let ((table (neoment-emoji-list)))
      (should (> (length table) 1000))
      ;; CLDR group order: smileys first.
      (should (equal (car table) '("😀 :grinning_face:" . "😀")))
      ;; Multi-code-point emoji are kept.
      (should (equal (cdr (assoc "😮‍💨 :face_exhaling:" table))
                     (string #x1F62E #x200D #x1F4A8)))
      (should (equal (cdr (assoc "😄 :grinning_face_with_smiling_eyes:" table)) "😄"))
      (should (equal (neoment-emoji-label "😄") "😄 :grinning_face_with_smiling_eyes:"))
      (should (equal (neoment-emoji-label "🇧🇷") "🇧🇷 :flag_brazil:"))
      (should-not (neoment-emoji-label "custom")))))

(ert-deftest neoment-actions-emoji-label-for ()
  (should (equal (neoment-emoji-label-for "flag: Brazil" "🇧🇷") "🇧🇷 :flag_brazil:"))
  (should (equal (neoment-emoji-label-for "face exhaling" (string #x1F62E #x200D #x1F4A8))
                 "😮‍💨 :face_exhaling:")))

(ert-deftest neoment-actions-emoji-table-fallback ()
  "Without the `C-x 8 e' data the table comes from `ucs-names'."
  (let ((neoment-emoji--table nil))
    (require 'emoji)
    (cl-letf (((symbol-function 'emoji--init) (lambda (&rest _) (error "No emoji data"))))
      (let ((table (neoment-emoji-list)))
        (should (> (length table) 500))
        (should (rassoc "👍" table))
        (should (equal (neoment-emoji-label "👍") "👍 :thumbs_up_sign:"))))
    (setq neoment-emoji--table nil)))

(ert-deftest neoment-actions-emoji-heart ()
  "The heart is the standard ❤️ (U+2764 U+FE0F) other clients send."
  (let ((neoment-emoji--table nil)
        (heart (string #x2764 #xFE0F)))
    (should (equal (cdr (assoc "❤️ :red_heart:" (neoment-emoji-list))) heart))
    (should (equal (neoment-emoji-label heart) "❤️ :red_heart:"))))

(ert-deftest neoment-actions-react-emoji-joins-heart ()
  "Reacting with the picker's heart joins another client's ❤️ bubble."
  (let ((heart (string #x2764 #xFE0F)))
    (neoment-actions-test
      (neoment-actions-test-msg "$a" "@alice:s" "hello" 0
                                :reactions `((,heart ("$rh" . "@bob:s"))))
      (neoment-actions-test-render)
      (neoment-actions-test-goto "hello")
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "❤️ :red_heart:")))
        (neoment-room-react-emoji))
      (should (equal (plist-get (car (last neoment-test--requests)) :json)
                     `((m.relates_to . ((rel_type . "m.annotation") (event_id . "$a")
                                        (key . ,heart))))))
      ;; The sync then adds our reaction under the key we sent.
      (let* ((message (neoment-room-get-message room "$a"))
             (key (cdr (assq 'key (alist-get 'm.relates_to
                                              (plist-get (car (last neoment-test--requests))
                                                         :json)))))
             (entry (assoc key (neoment-message-reactions message))))
        (if entry
            (setcdr entry (append (cdr entry) '(("$new" . "@me:s"))))
          (setf (neoment-message-reactions message)
                (append (neoment-message-reactions message)
                        `((,key ("$new" . "@me:s")))))))
      (neoment-actions-test-render)
      (goto-char (point-min))
      (search-forward heart)
      (let ((keys nil) (pos (line-beginning-position)))
        (while (< pos (line-end-position))
          (let ((k (get-text-property pos 'neoment-reaction)))
            (when k (cl-pushnew k keys :test #'equal)))
          (setq pos (1+ pos)))
        (should (= (length keys) 1))
        (should (string-search (concat heart " 2")
                               (buffer-substring (line-beginning-position)
                                                 (line-end-position))))))))

;;;; 7.4 Redact, read marker, forward, event

(ert-deftest neoment-actions-redact ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "mine")
    (cl-letf (((symbol-function 'read-string) (lambda (prompt &rest _)
                                                (should (equal prompt "Redact message reason: "))
                                                "")))
      (neoment-room-redact))
    (let ((req (car neoment-test--requests)))
      (should (string-match-p "/rooms/%21r%3As/redact/%24m/neoment-el-" (plist-get req :url)))
      (should (equal (plist-get req :json) '((reason . "")))))
    (setq neoment-actions-test--http (lambda (_) '(:error (:status 403 :error "Forbidden"))))
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "spam")))
      (neoment-room-redact))
    (should (neoment-test-message-p "Error redacting message: Forbidden"))))

(ert-deftest neoment-actions-set-read-marker ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setf (neoment-room-fully-read room) "$m")
    (neoment-actions-test-render)
    (should-not (string-search "New messages" (buffer-string)))
    (neoment-actions-test-goto "hello")
    (neoment-room-set-read-marker)
    (should (equal (plist-get (car neoment-test--requests) :json)
                   '((m.fully_read . "$a") (m.read . "$a"))))
    (should (equal (neoment-room-fully-read room) "$a"))
    (let ((marker (string-search "New messages" (buffer-string))))
      (should marker)
      (should (< (string-search "hello" (buffer-string)) marker (string-search "line1" (buffer-string)))))))

;;;; Who read

(defun neoment-actions-test-receipt (user event-id ts &optional thread)
  "Keep USER's receipt on EVENT-ID at TS in THREAD (default main) of !r:s."
  (let* ((all (neoment-room-receipts (neoment-get-room "!r:s")))
         (key (or thread "main"))
         (users (or (gethash key all) (puthash key (make-hash-table :test 'equal) all))))
    (puthash user (list :event-id event-id :ts ts) users)))

(defun neoment-actions-test-who-read ()
  "Add hi and bye, Bob's receipt on hi at 10:32 and Carol's on bye."
  (neoment-test-set-member-name "!r:s" "@carol:s" "Carol")
  (neoment-actions-test-msg "$hi" "@alice:s" "hi" 0)
  (neoment-actions-test-msg "$bye" "@alice:s" "bye" 1)
  (neoment-actions-test-receipt "@bob:s" "$hi" (* 1000 (+ 1795424400 (* 60 92))))
  (neoment-actions-test-receipt "@carol:s" "$bye" (* 1000 (+ 1795424400 (* 60 95))))
  (neoment-actions-test-receipt "@me:s" "$bye" (* 1000 (+ 1795424400 (* 60 99))))
  (neoment-actions-test-render))

(defun neoment-actions-test-receipts-buffer ()
  "Return the text of the read receipts buffer, then kill it."
  (let ((buffer (get-buffer "*neoment-read-receipts*")))
    (prog1 (and buffer (with-current-buffer buffer
                         (should (derived-mode-p 'special-mode))
                         (should (eq (keymap-lookup (current-local-map) "q") 'quit-window))
                         (buffer-string)))
      (when buffer (kill-buffer buffer)))))

(ert-deftest neoment-actions-who-read ()
  (neoment-actions-test
    (neoment-actions-test-who-read)
    (neoment-actions-test-goto "hi")
    (neoment-room-show-read-receipts)
    (should (equal (neoment-actions-test-receipts-buffer)
                   (concat "Carol (@carol:s)  2026-11-23 10:35\n"
                           "Bob (@bob:s)  2026-11-23 10:32\n")))
    ;; Works with the receipt lines turned off.
    (let ((neoment-show-read-receipts nil))
      (neoment-actions-test-render)
      (neoment-actions-test-goto "hi")
      (neoment-room-show-read-receipts)
      (should (string-search "Bob (@bob:s)" (neoment-actions-test-receipts-buffer))))))

(ert-deftest neoment-actions-who-read-nobody ()
  (neoment-actions-test
    (neoment-actions-test-who-read)
    (neoment-actions-test-msg "$new" "@alice:s" "newest" 2)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "newest")
    (neoment-room-show-read-receipts)
    (should (neoment-test-message-p "Nobody else has read this message yet"))
    (should-not (neoment-actions-test-receipts-buffer))))

(ert-deftest neoment-actions-who-read-no-message ()
  (neoment-actions-test
    (neoment-actions-test-who-read)
    (goto-char (point-min))
    (should (string-search "November" (neoment-test-display-current-line)))
    (neoment-room-show-read-receipts)
    (should (neoment-test-message-p "No message under the cursor"))
    (should-not (neoment-actions-test-receipts-buffer))))

(ert-deftest neoment-actions-who-read-from-menu ()
  (neoment-actions-test
    (neoment-actions-test-who-read)
    (neoment-actions-test-goto "bye")
    (let ((command (neoment-actions-test-menu-command "W")))
      (should (eq command 'neoment-room-show-read-receipts))
      (call-interactively command))
    (should (equal (neoment-actions-test-receipts-buffer)
                   "Carol (@carol:s)  2026-11-23 10:35\n"))))

(ert-deftest neoment-actions-forward ()
  (neoment-actions-test
    (let ((target (neoment-get-room "!t:s")))
      (setf (neoment-room-name target) "target"
            (neoment-room-encryption target) 'unencrypted)
      (puthash "@me:s" t (neoment-room-members target)))
    (neoment-actions-test-msg "$i" "@alice:s" "pic" 0
                              :formatted-content "<strong>pic</strong>"
                              :attachment '(:type image :filename "pic.png" :mimetype "image/png"
                                                  :mxc-url "mxc://s/pic" :size 5))
    (neoment-actions-test-render)
    (neoment-actions-test-goto-id "$i")
    (let (opened prompt)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (setq opened id)))
                (neoment-room-picker-function
                 (lambda (_items callback p) (setq prompt p) (funcall callback "!t:s"))))
        (neoment-room-forward))
      (should (equal prompt "Forward to room: "))
      (should (equal opened "!t:s"))
      (let ((json (plist-get (car neoment-test--requests) :json)))
        (should (string-search "/rooms/%21t%3As/send/m.room.message/"
                               (plist-get (car neoment-test--requests) :url)))
        (should (equal (alist-get 'body json) "**pic**"))
        (should (equal (alist-get 'url json) "mxc://s/pic"))
        (should (equal (alist-get 'msgtype json) "m.image")))
      (should (neoment-test-message-p "Message forwarded to target")))))

;; Issue #67: a message saved before attachment info was validated may
;; hold a malformed mimetype or size; forwarding drops them.
(ert-deftest neoment-actions-forward-stale-attachment-info ()
  (dolist (stale '((3 . "5") ((:a 1) . -1) (:false . 1.5)))
    (neoment-actions-test
      (let ((target (neoment-get-room "!t:s")))
        (setf (neoment-room-name target) "target"
              (neoment-room-encryption target) 'unencrypted)
        (puthash "@me:s" t (neoment-room-members target)))
      (neoment-actions-test-msg "$i" "@alice:s" "pic.png" 0
                                :attachment `(:type file :filename "pic.png"
                                                    :mimetype ,(car stale)
                                                    :mxc-url "mxc://s/pic"
                                                    :size ,(cdr stale)))
      (neoment-actions-test-render)
      (neoment-actions-test-goto "pic.png")
      (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
                (neoment-room-picker-function
                 (lambda (_items callback _p) (funcall callback "!t:s"))))
        (neoment-room-forward))
      (let ((json (plist-get (car neoment-test--requests) :json)))
        (should (equal (alist-get 'url json) "mxc://s/pic"))
        (should (equal (alist-get 'msgtype json) "m.file"))
        (should-not (assq 'info json))
        (should-not (string-search ":null" (neoment-json-encode json)))))))

;; Issue #98: the forwarded msgtype comes from the attachment type, and
;; a missing or malformed filename is left out instead of sent as `{}'.
(ert-deftest neoment-actions-forward-type-without-filename ()
  (dolist (filename '(nil 5))
    (neoment-actions-test
      (let ((target (neoment-get-room "!t:s")))
        (setf (neoment-room-name target) "target"
              (neoment-room-encryption target) 'unencrypted)
        (puthash "@me:s" t (neoment-room-members target)))
      (neoment-actions-test-msg "$i" "@alice:s" "a picture" 0
                                :attachment (list :type 'image :mxc-url "mxc://s/pic"))
      (neoment-actions-test-render)
      (neoment-actions-test-goto "a picture")
      ;; A malformed saved filename, set after rendering so only
      ;; forwarding sees it.
      (when filename
        (let ((message (neoment-room-message-at-point)))
          (setf (neoment-message-attachment message)
                (plist-put (copy-sequence (neoment-message-attachment message))
                           :filename filename))))
      (let* ((send (symbol-function 'neoment-compose-send))
             (sent :none))
        (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
                  ((symbol-function 'neoment-compose-send)
                   (lambda (&rest args)
                     (setq sent (plist-get (cddr args) :attachment))
                     (apply send args)))
                  (neoment-room-picker-function
                   (lambda (_items callback _p) (funcall callback "!t:s"))))
          (neoment-room-forward))
        ;; Forward itself passes the type and no malformed filename.
        (should (eq (plist-get sent :type) 'image))
        (should-not (plist-get sent :filename)))
      (let ((json (plist-get (car neoment-test--requests) :json)))
        (should (equal (alist-get 'url json) "mxc://s/pic"))
        (should (equal (alist-get 'msgtype json) "m.image"))
        (should-not (assq 'filename json))
        (should-not (string-search "\"filename\"" (neoment-json-encode json)))))))

;; Issue #98: a sticker parsed from its event, with no mimetype and no
;; filename, forwards as an `m.image' without a `filename' key.
(ert-deftest neoment-actions-forward-parsed-sticker ()
  (neoment-actions-test
    (let ((target (neoment-get-room "!t:s")))
      (setf (neoment-room-name target) "target"
            (neoment-room-encryption target) 'unencrypted)
      (puthash "@me:s" t (neoment-room-members target)))
    (neoment-events-handle
     (neoment-get-room "!r:s")
     (neoment-test-event "m.sticker" :id "$st" :ts (* 1000 1795424400)
                         :content '((body . "a sticker") (url . "mxc://s/st"))))
    (let ((attachment (neoment-message-attachment
                       (neoment-room-get-message (neoment-get-room "!r:s") "$st"))))
      (should (eq (plist-get attachment :type) 'image))
      (should-not (plist-get attachment :mimetype))
      (should-not (plist-get attachment :filename)))
    (neoment-actions-test-render)
    (neoment-actions-test-goto "a sticker")
    (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
              (neoment-room-picker-function
               (lambda (_items callback _p) (funcall callback "!t:s"))))
      (neoment-room-forward))
    (let ((json (plist-get (car neoment-test--requests) :json)))
      (should (equal (alist-get 'url json) "mxc://s/st"))
      (should (equal (alist-get 'msgtype json) "m.image"))
      (should-not (assq 'filename json)))))

;;;; Attachment conversion, forward and edit (issue #126)

(defun neoment-actions-test-goto-id (id)
  "Move to the message ID."
  (goto-char (point-min))
  (let ((match (text-property-search-forward 'neoment-message id #'equal)))
    (should match)
    (goto-char (prop-match-beginning match))))

(defun neoment-actions-test-own-event (id content)
  "Handle the user's own `m.room.message' ID with CONTENT and render."
  (neoment-events-handle
   (neoment-get-room "!r:s")
   (neoment-test-event "m.room.message" :id id :sender "@me:s"
                       :ts (* 1000 1795424400) :content content))
  (neoment-actions-test-render))

(defun neoment-actions-test-edit-send (id text)
  "Edit the message ID, replace the prefill with TEXT, send it.
Return the sent content."
  (neoment-actions-test-goto-id id)
  (setq neoment-test--requests nil)
  (let ((buffer (neoment-room-edit)))
    (should (bufferp buffer))
    (with-current-buffer buffer
      (erase-buffer)
      (insert text)
      (neoment-compose-send-and-close))
    (should-not (buffer-live-p buffer))
    (plist-get (car neoment-test--requests) :json)))

(defun neoment-actions-test-edit-prefill (id)
  "Open the edit of the message ID and return its buffer text and name."
  (neoment-actions-test-goto-id id)
  (let ((buffer (neoment-room-edit)))
    (prog1 (with-current-buffer buffer (cons (buffer-string) (buffer-name)))
      (kill-buffer buffer))))

(ert-deftest neoment-actions-compose-attachment ()
  ;; A full video attachment keeps its info, with the mxc as :url.
  (should (equal (neoment-room--compose-attachment
                  '(:type video :mimetype "video/mp4" :mxc-url "mxc://s/v"
                          :url "https://h/v" :filename "v.mp4" :size 100
                          :duration 5000
                          :thumbnail (:type image :filename "thumbnail"
                                            :url "https://h/t" :mxc-url "mxc://s/t"
                                            :height 240 :width 320
                                            :mimetype "image/jpeg")))
                 '(:type video :url "mxc://s/v" :filename "v.mp4"
                         :mimetype "video/mp4" :size 100 :width nil :height nil
                         :duration 5000
                         :thumbnail (:mxc-url "mxc://s/t" :width 320 :height 240
                                              :mimetype "image/jpeg"))))
  ;; A location has no mxc url.
  (should-not (neoment-room--compose-attachment
               '(:type location :url "https://maps/x" :thumbnail nil)
               "geo"))
  (should-not (neoment-room--compose-attachment nil "a.png"))
  ;; Malformed saved values are dropped without an error.
  (let ((a (neoment-room--compose-attachment
            '(:type image :mxc-url "mxc://s/a" :filename 5 :mimetype 3
                    :width "640" :height 0 :duration -1 :size 1.5
                    :thumbnail (:mxc-url "https://x/t" :width 3)))))
    (should (equal (plist-get a :url) "mxc://s/a"))
    (dolist (key '(:filename :mimetype :width :height :duration :size :thumbnail))
      (should-not (plist-get a key))))
  (should (equal (plist-get (neoment-room--compose-attachment
                             '(:type video :mxc-url "mxc://s/v"
                                     :thumbnail (:mxc-url "mxc://s/t" :width "3"
                                                          :height -2 :mimetype 7)))
                            :thumbnail)
                 '(:mxc-url "mxc://s/t" :width nil :height nil :mimetype nil)))
  ;; BODY becomes the filename only when it looks like one.
  (let ((attachment '(:type image :mxc-url "mxc://s/a" :mimetype "image/png")))
    (should (equal (plist-get (neoment-room--compose-attachment attachment "cat.png")
                              :filename)
                   "cat.png"))
    (should-not (plist-get (neoment-room--compose-attachment attachment "look at this")
                           :filename))
    (should-not (plist-get (neoment-room--compose-attachment attachment) :filename))
    ;; A real filename wins over BODY.
    (should (equal (plist-get (neoment-room--compose-attachment
                               (append '(:filename "a.png") attachment) "cat.png")
                              :filename)
                   "a.png"))))

(ert-deftest neoment-actions-forward-keeps-dimensions ()
  (neoment-actions-test
    (let ((target (neoment-get-room "!t:s")))
      (setf (neoment-room-name target) "target"
            (neoment-room-encryption target) 'unencrypted)
      (puthash "@me:s" t (neoment-room-members target)))
    (neoment-events-handle
     (neoment-get-room "!r:s")
     (neoment-test-event "m.room.message" :id "$i" :ts (* 1000 1795424400)
                         :content '((msgtype . "m.image") (body . "a view")
                                    (url . "mxc://s/a")
                                    (info . ((mimetype . "image/png") (size . 10)
                                             (w . 640) (h . 480))))))
    (neoment-actions-test-render)
    (neoment-actions-test-goto-id "$i")
    (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
              (neoment-room-picker-function
               (lambda (_items callback _p) (funcall callback "!t:s"))))
      (neoment-room-forward))
    (let ((json (plist-get (car neoment-test--requests) :json)))
      (should (equal (alist-get 'url json) "mxc://s/a"))
      (should (equal (alist-get 'info json)
                     '((mimetype . "image/png") (size . 10) (w . 640) (h . 480)))))))

;; Review of PR #147: a video keeps w, h and its thumbnail when edited.
(ert-deftest neoment-actions-edit-video-keeps-info ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$v" '((msgtype . "m.video") (body . "clip") (filename . "v.mp4")
            (url . "mxc://s/v")
            (info . ((mimetype . "video/mp4") (size . 2048) (duration . 5000)
                     (w . 1280) (h . 720) (thumbnail_url . "mxc://s/t")
                     (thumbnail_info . ((w . 320) (h . 180)
                                        (mimetype . "image/jpeg")))))))
    (let ((new (alist-get 'm.new_content
                          (neoment-actions-test-edit-send "$v" "new clip"))))
      (should (equal (alist-get 'msgtype new) "m.video"))
      (should (equal (alist-get 'url new) "mxc://s/v"))
      (should (equal (alist-get 'info new)
                     '((mimetype . "video/mp4") (size . 2048) (w . 1280) (h . 720)
                       (duration . 5000) (thumbnail_url . "mxc://s/t")
                       (thumbnail_info . ((w . 320) (h . 180)
                                          (mimetype . "image/jpeg")))))))))

;; Review of PR #147: an image keeps its thumbnail when forwarded.
(ert-deftest neoment-actions-forward-image-thumbnail ()
  (neoment-actions-test
    (let ((target (neoment-get-room "!t:s")))
      (setf (neoment-room-name target) "target"
            (neoment-room-encryption target) 'unencrypted)
      (puthash "@me:s" t (neoment-room-members target)))
    (neoment-actions-test-own-event
     "$i" '((msgtype . "m.image") (body . "a view") (url . "mxc://s/a")
            (info . ((mimetype . "image/png") (size . 10) (w . 640) (h . 480)
                     (thumbnail_url . "mxc://s/t")
                     (thumbnail_info . ((w . 64) (h . 48)
                                        (mimetype . "image/png")))))))
    (neoment-actions-test-goto-id "$i")
    (setq neoment-test--requests nil)
    (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
              (neoment-room-picker-function
               (lambda (_items callback _p) (funcall callback "!t:s"))))
      (neoment-room-forward))
    (should (equal (alist-get 'info (plist-get (car neoment-test--requests) :json))
                   '((mimetype . "image/png") (size . 10) (w . 640) (h . 480)
                     (thumbnail_url . "mxc://s/t")
                     (thumbnail_info . ((w . 64) (h . 48)
                                        (mimetype . "image/png"))))))))

;; Issue #129: a media message whose body is just its filename is
;; forwarded without a caption, so the filename is not sent as markdown.
(defun neoment-actions-test-forward-event (content)
  "Forward the event `$i' with CONTENT to `!t:s'; return the sent JSON."
  (let ((target (neoment-get-room "!t:s")))
    (setf (neoment-room-name target) "target"
          (neoment-room-encryption target) 'unencrypted)
    (puthash "@me:s" t (neoment-room-members target)))
  (neoment-actions-test-own-event "$i" content)
  (neoment-actions-test-goto-id "$i")
  (setq neoment-test--requests nil)
  (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
            (neoment-room-picker-function
             (lambda (_items callback _p) (funcall callback "!t:s"))))
    (neoment-room-forward))
  (plist-get (car neoment-test--requests) :json))

(ert-deftest neoment-actions-forward-filename-body-captionless ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "my_file_name.png")
                   (filename . "my_file_name.png") (url . "mxc://s/a")
                   (info . ((mimetype . "image/png") (size . 10)))))))
      (should (equal (alist-get 'body json) "my_file_name.png"))
      (should (equal (alist-get 'filename json) "my_file_name.png"))
      (should-not (assq 'format json))
      (should-not (assq 'formatted_body json)))))

(ert-deftest neoment-actions-forward-filename-body-without-filename ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "my_file_name.png")
                   (url . "mxc://s/a")
                   (info . ((mimetype . "image/png") (size . 10)))))))
      (should (equal (alist-get 'body json) "my_file_name.png"))
      (should (equal (alist-get 'filename json) "my_file_name.png"))
      (should-not (assq 'format json))
      (should-not (assq 'formatted_body json)))))

(ert-deftest neoment-actions-forward-filename-body-drops-formatted-body ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "pic.png")
                   (format . "org.matrix.custom.html")
                   (formatted_body . "<em>pic</em>.png")
                   (filename . "pic.png") (url . "mxc://s/a")
                   (info . ((mimetype . "image/png") (size . 10)))))))
      (should (equal (alist-get 'body json) "pic.png"))
      (should (equal (alist-get 'filename json) "pic.png"))
      (should-not (assq 'format json))
      (should-not (assq 'formatted_body json)))))

(ert-deftest neoment-actions-forward-malformed-filename-body ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "pic.png")
                   (filename . 5) (url . "mxc://s/a")
                   (info . ((mimetype . "image/png") (size . 10)))))))
      (should (equal (alist-get 'body json) "pic.png"))
      (should (equal (alist-get 'filename json) "pic.png")))))

(ert-deftest neoment-actions-forward-attachment-caption ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "look **here**")
                   (format . "org.matrix.custom.html")
                   (formatted_body . "look <strong>here</strong>")
                   (filename . "a.png") (url . "mxc://s/a")
                   (info . ((mimetype . "image/png") (size . 10)))))))
      (should (equal (alist-get 'body json) "look **here**"))
      (should (equal (alist-get 'filename json) "a.png"))
      (should (equal (alist-get 'format json) "org.matrix.custom.html"))
      (should (string-search "<strong>here</strong>"
                             (alist-get 'formatted_body json))))))

;; Issue #132: a forwarded image keeps a valid size, and an unknown
;; size or mimetype is left out instead of sent as null.
(ert-deftest neoment-actions-forward-image-keeps-size ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "a view") (url . "mxc://s/a")
                   (info . ((mimetype . "image/png") (size . 2048)))))))
      (should (equal (alist-get 'msgtype json) "m.image"))
      (should (equal (alist-get 'info json) '((mimetype . "image/png") (size . 2048))))
      (should-not (string-search "\"size\":null" (neoment-json-encode json))))))

(ert-deftest neoment-actions-forward-image-without-size ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.image") (body . "a view") (url . "mxc://s/a")
                   (info . ((mimetype . "image/png")))))))
      (should (equal (alist-get 'info json) '((mimetype . "image/png"))))
      (should-not (string-search ":null" (neoment-json-encode json))))))

(ert-deftest neoment-actions-forward-file-without-size ()
  (neoment-actions-test
    (let ((json (neoment-actions-test-forward-event
                 '((msgtype . "m.file") (body . "the report") (filename . "r.pdf")
                   (url . "mxc://s/r") (info . ((mimetype . "application/pdf")))))))
      (should (equal (alist-get 'msgtype json) "m.file"))
      (should (equal (alist-get 'info json) '((mimetype . "application/pdf"))))
      (should-not (string-search ":null" (neoment-json-encode json))))))

(ert-deftest neoment-actions-edit-file-without-size ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$f" '((msgtype . "m.file") (body . "the report") (filename . "r.pdf")
            (url . "mxc://s/r") (info . ((mimetype . "application/pdf")))))
    (let* ((c (neoment-actions-test-edit-send "$f" "new report"))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'msgtype new) "m.file"))
      (should (equal (alist-get 'info new) '((mimetype . "application/pdf"))))
      (should-not (string-search ":null" (neoment-json-encode c))))))

(ert-deftest neoment-actions-edit-location ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$l" '((msgtype . "m.location") (body . "here") (geo_uri . "geo:1,2")))
    (neoment-actions-test-goto-id "$l")
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (push args opened))))
        (neoment-room-edit))
      (should-not opened))
    (should (neoment-test-message-p "Location messages cannot be edited"))))

(ert-deftest neoment-actions-forward-location ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$l" '((msgtype . "m.location") (body . "here") (geo_uri . "geo:1,2")))
    (neoment-actions-test-goto-id "$l")
    (setq neoment-test--requests nil)
    (let (picked)
      (cl-letf (((symbol-function 'neoment-rooms-pick)
                 (lambda (&rest args) (push args picked))))
        (neoment-room-forward))
      (should-not picked))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p "Location messages cannot be forwarded"))))

(defun neoment-actions-test-sticker (id sender)
  "Handle the sticker ID from SENDER and render."
  (neoment-events-handle
   (neoment-get-room "!r:s")
   (neoment-test-event "m.sticker" :id id :sender sender
                       :ts (* 1000 1795424400)
                       :content '((body . "cat") (url . "mxc://s/st")
                                  (info . ((mimetype . "image/png"))))))
  (neoment-actions-test-render))

(ert-deftest neoment-actions-edit-own-sticker ()
  (neoment-actions-test
    (neoment-actions-test-sticker "$st" "@me:s")
    (neoment-actions-test-goto-id "$st")
    (setq neoment-test--requests nil)
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (push args opened))))
        (neoment-room-edit))
      (should-not opened))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p "Stickers cannot be edited"))))

(ert-deftest neoment-actions-edit-others-sticker ()
  (neoment-actions-test
    (neoment-actions-test-sticker "$st" "@bob:s")
    (neoment-actions-test-goto-id "$st")
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (push args opened))))
        (neoment-room-edit))
      (should-not opened))
    (should (neoment-test-message-p "You can only edit your own messages"))
    (should-not (neoment-test-message-p "Stickers cannot be edited"))))

(ert-deftest neoment-actions-edit-passes-attachment ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$i" '((msgtype . "m.image") (body . "old") (filename . "a.png")
            (url . "mxc://s/a")
            (info . ((mimetype . "image/png") (size . 10) (w . 640) (h . 480)))))
    (neoment-actions-test-msg "$t" "@me:s" "plain" 3)
    (neoment-actions-test-render)
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (room-id &rest args) (push (cons room-id args) opened))))
        (neoment-actions-test-goto-id "$i")
        (neoment-room-edit)
        (should (equal (plist-get (cdar opened) :attachment)
                       '(:type image :url "mxc://s/a" :filename "a.png"
                               :mimetype "image/png" :size 10 :width 640
                               :height 480 :duration nil :thumbnail nil)))
        (neoment-actions-test-goto-id "$t")
        (neoment-room-edit)
        (should (eq (plist-get (plist-get (cdar opened) :relation) :type) 'replace))
        (should-not (plist-get (cdar opened) :attachment))))))

(ert-deftest neoment-actions-edit-image-caption ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$i" '((msgtype . "m.image") (body . "old") (filename . "a.png")
            (url . "mxc://s/a")
            (info . ((mimetype . "image/png") (size . 10) (w . 640) (h . 480)))))
    (should (equal (neoment-actions-test-edit-prefill "$i")
                   '("old" . "*neoment-compose: Editing message on dev with the attachment a.png*")))
    (let* ((json (neoment-actions-test-edit-send "$i" "new"))
           (new (alist-get 'm.new_content json)))
      (should (equal (alist-get 'msgtype new) "m.image"))
      (should (equal (alist-get 'body new) "new"))
      (should (equal (alist-get 'filename new) "a.png"))
      (should (equal (alist-get 'url new) "mxc://s/a"))
      (should (equal (alist-get 'info new)
                     '((mimetype . "image/png") (size . 10) (w . 640) (h . 480))))
      (should (equal (alist-get 'm.relates_to json)
                     '((rel_type . "m.replace") (event_id . "$i")))))))

;; Issue #148: an edit of an emote or a notice keeps its msgtype.
(defun neoment-actions-test-should-msgtype (json msgtype)
  "Check that the edit JSON and its `m.new_content' have MSGTYPE."
  (should (equal (alist-get 'msgtype json) msgtype))
  (should (equal (alist-get 'msgtype (alist-get 'm.new_content json)) msgtype)))

(ert-deftest neoment-actions-edit-emote ()
  (neoment-actions-test
    (neoment-actions-test-own-event "$e" '((msgtype . "m.emote") (body . "waves")))
    (let ((json (neoment-actions-test-edit-send "$e" "waves back")))
      (neoment-actions-test-should-msgtype json "m.emote")
      (should (equal (alist-get 'body json) "* waves back"))
      (should (equal (alist-get 'body (alist-get 'm.new_content json)) "waves back"))
      (should (equal (alist-get 'm.relates_to json)
                     '((rel_type . "m.replace") (event_id . "$e")))))))

(ert-deftest neoment-actions-edit-notice ()
  (neoment-actions-test
    (neoment-actions-test-own-event "$n" '((msgtype . "m.notice") (body . "build failed")))
    (neoment-actions-test-should-msgtype
     (neoment-actions-test-edit-send "$n" "build passed") "m.notice")))

(ert-deftest neoment-actions-edit-emote-edited-before ()
  (neoment-actions-test
    (neoment-actions-test-own-event "$e" '((msgtype . "m.emote") (body . "waves")))
    (neoment-actions-test-own-event
     "$x" '((msgtype . "m.emote") (body . "* waves twice")
            (m.new_content . ((msgtype . "m.emote") (body . "waves twice")))
            (m.relates_to . ((rel_type . "m.replace") (event_id . "$e")))))
    (let ((json (neoment-actions-test-edit-send "$e" "waves thrice")))
      (should (equal (alist-get 'msgtype (alist-get 'm.new_content json)) "m.emote"))
      (should (equal (alist-get 'm.relates_to json)
                     '((rel_type . "m.replace") (event_id . "$e")))))))

(ert-deftest neoment-actions-edit-cached-emote ()
  (neoment-actions-test
    (neoment-actions-test-own-event "$e" '((msgtype . "m.emote") (body . "waves")))
    ;; Reload the room from the cache: it keeps only its last message,
    ;; and no raw event.
    (let ((data (neoment-json-decode (neoment-json-encode (neoment-storage-cache-json))))
          (old (neoment-get-room "!r:s")))
      (neoment-storage-load-cache-json data)
      (let ((room (neoment-get-room "!r:s")))
        (should-not (eq room old))
        (should-not (gethash "$e" (neoment-room-events room)))
        (should (equal (neoment-message-msgtype (neoment-room-get-message room "$e"))
                       "m.emote"))
        (setf (neoment-room-name room) "dev")
        (puthash "@me:s" t (neoment-room-members room))))
    ;; The room is not tracked again: that would drop the cached message.
    (neoment-actions-test-render)
    (should (equal (alist-get 'msgtype
                              (alist-get 'm.new_content
                                         (neoment-actions-test-edit-send "$e" "waves back")))
                   "m.emote"))))

(ert-deftest neoment-actions-edit-text-message ()
  (neoment-actions-test
    (neoment-actions-test-own-event "$t" '((msgtype . "m.text") (body . "hello")))
    (neoment-actions-test-should-msgtype
     (neoment-actions-test-edit-send "$t" "hello there") "m.text")))

;; Issue #146: an edit of a formatted message keeps its formatting and
;; its mentions when the prefill is sent unchanged.
(ert-deftest neoment-actions-edit-formatted-message ()
  (neoment-actions-test
    (puthash "@alice:s" t (neoment-room-members (neoment-get-room "!r:s")))
    (neoment-actions-test-own-event
     "$b" '((msgtype . "m.text") (body . "see docs")
            (format . "org.matrix.custom.html")
            (formatted_body . "see <strong>docs</strong>")))
    (neoment-actions-test-own-event
     "$p" '((msgtype . "m.text") (body . "hi Alice, see this")
            (format . "org.matrix.custom.html")
            (formatted_body . "hi <a href=\"https://matrix.to/#/@alice:s\">Alice</a>, see <em>this</em>")))
    (let ((prefill (car (neoment-actions-test-edit-prefill "$b"))))
      (should (equal prefill "see **docs**"))
      (let ((new (alist-get 'm.new_content (neoment-actions-test-edit-send "$b" prefill))))
        (should (equal (alist-get 'formatted_body new) "see <strong>docs</strong>"))))
    (let ((prefill (car (neoment-actions-test-edit-prefill "$p"))))
      (should (equal prefill "hi @alice:s, see *this*"))
      (let ((new (alist-get 'm.new_content (neoment-actions-test-edit-send "$p" prefill))))
        (should (equal (alist-get 'formatted_body new)
                       "hi <a href=\"https://matrix.to/#/@alice:s\">Alice</a>, see <em>this</em>"))
        (should (equal (alist-get 'm.mentions new) '((user_ids . ["@alice:s"]))))))))

(ert-deftest neoment-actions-edit-file-stays-file ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$f" '((msgtype . "m.file") (body . "r.pdf") (filename . "r.pdf")
            (url . "mxc://s/r") (info . ((mimetype . "application/pdf")))))
    (let ((new (alist-get 'm.new_content
                          (neoment-actions-test-edit-send "$f" "the report"))))
      (should (equal (alist-get 'msgtype new) "m.file"))
      (should (equal (alist-get 'url new) "mxc://s/r"))
      (should (equal (alist-get 'info new) '((mimetype . "application/pdf")))))))

(ert-deftest neoment-actions-edit-after-lost-attachment ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$i" '((msgtype . "m.image") (body . "old") (filename . "a.png")
            (url . "mxc://s/a")
            (info . ((mimetype . "image/png") (size . 10)))))
    ;; An earlier broken edit sent the image as plain text.
    (neoment-events-handle
     (neoment-get-room "!r:s")
     (neoment-test-event "m.room.message" :id "$e" :sender "@me:s"
                         :ts (* 1000 1795424460)
                         :content '((msgtype . "m.text") (body . "* broken")
                                    (m.new_content . ((msgtype . "m.text")
                                                      (body . "broken")))
                                    (m.relates_to . ((rel_type . "m.replace")
                                                     (event_id . "$i"))))))
    (neoment-actions-test-render)
    (let ((message (neoment-room-get-message (neoment-get-room "!r:s") "$i")))
      (should (equal (neoment-message-content message) "broken"))
      (should (equal (plist-get (neoment-message-attachment message) :mxc-url)
                     "mxc://s/a")))
    (let ((new (alist-get 'm.new_content
                          (neoment-actions-test-edit-send "$i" "fixed"))))
      (should (equal (alist-get 'msgtype new) "m.image"))
      (should (equal (alist-get 'body new) "fixed"))
      (should (equal (alist-get 'url new) "mxc://s/a"))
      (should (equal (alist-get 'info new) '((mimetype . "image/png") (size . 10)))))))

(ert-deftest neoment-actions-edit-old-style-attachment ()
  (neoment-actions-test
    ;; No filename and the body is the file name: prefilled empty, and a
    ;; cleared caption falls back to it.
    (neoment-actions-test-own-event
     "$c" '((msgtype . "m.image") (body . "cat.png") (url . "mxc://s/c")
            (info . ((mimetype . "image/png")))))
    (should (equal (neoment-actions-test-edit-prefill "$c")
                   '("" . "*neoment-compose: Editing message on dev with the attachment cat.png*")))
    (let* ((json (neoment-actions-test-edit-send "$c" ""))
           (new (alist-get 'm.new_content json)))
      (should (equal (alist-get 'body new) "cat.png"))
      (should (equal (alist-get 'filename new) "cat.png"))
      (should-not (assq 'format new))
      (should-not (assq 'formatted_body new))
      (should (equal (alist-get 'body json) "* cat.png")))))

(ert-deftest neoment-actions-edit-no-filename-real-caption ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$c" '((msgtype . "m.image") (body . "look at this") (url . "mxc://s/c")
            (info . ((mimetype . "image/png")))))
    (should (equal (car (neoment-actions-test-edit-prefill "$c")) "look at this"))
    (let* ((json (neoment-actions-test-edit-send "$c" ""))
           (new (alist-get 'm.new_content json)))
      (should (equal (alist-get 'msgtype new) "m.image"))
      (should (equal (alist-get 'body new) "attachment"))
      (should-not (assq 'filename new))
      (should-not (string-search "\"filename\"" (neoment-json-encode json))))))

(ert-deftest neoment-actions-edit-remove-caption ()
  (neoment-actions-test
    (neoment-actions-test-own-event
     "$i" '((msgtype . "m.image") (body . "old") (filename . "a.png")
            (url . "mxc://s/a") (info . ((mimetype . "image/png")))))
    (let* ((json (neoment-actions-test-edit-send "$i" ""))
           (new (alist-get 'm.new_content json)))
      (should (equal (alist-get 'msgtype new) "m.image"))
      (should (equal (alist-get 'body new) "a.png"))
      (should (equal (alist-get 'filename new) "a.png"))
      (should (equal (alist-get 'url new) "mxc://s/a"))
      (should-not (assq 'format new))
      (should-not (assq 'formatted_body new))
      (should (equal (alist-get 'body json) "* a.png")))))

(ert-deftest neoment-actions-show-event ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (neoment-room-show-event)
    (should (neoment-test-message-p "Event not found for this message"))
    (puthash "$a" '((type . "m.room.message") (event_id . "$a") (content . ((body . "hello"))))
             (neoment-room-events room))
    (neoment-actions-test-goto "hello")
    (save-window-excursion
      (neoment-room-show-event)
      (should (equal header-line-format "Event: $a"))
      (should (string-search "\"body\": \"hello\"" (buffer-string)))
      (kill-buffer))))

(ert-deftest neoment-actions-show-event-with-arrays ()
  ;; Decoded form of an event holding arrays of objects and of strings
  ;; (issue #135).
  (neoment-actions-test
    (neoment-actions-test-standard)
    (puthash "$a" '((type . "m.room.message") (event_id . "$a")
                    (content . ((body . "hello")
                                (m.url_previews
                                 ((matched_url . "https://t.me/iv?rhash=x&url=y")))
                                (m.mentions . ((user_ids "@a:s" "@b:s"))))))
             (neoment-room-events room))
    (neoment-actions-test-goto "hello")
    (save-window-excursion
      (call-interactively (keymap-lookup neoment-room-mode-map "V"))
      (should (equal header-line-format "Event: $a"))
      (let ((text (buffer-string)))
        (should (string-match-p
                 (concat "\"m\\.url_previews\": \\[[ \t\n]*{[ \t\n]*"
                         "\"matched_url\": \"https://t\\.me/iv\\?rhash=x&url=y\""
                         "[ \t\n]*}[ \t\n]*\\]")
                 text))
        (should (string-match-p
                 (concat "\"user_ids\": \\[[ \t\n]*\"@a:s\",[ \t\n]*"
                         "\"@b:s\"[ \t\n]*\\]")
                 text)))
      (kill-buffer))))

;;;; 7.5 Go to replied

(ert-deftest neoment-actions-goto-replied ()
  ;; Found.
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "line1")
    (let ((from (point)))
      (neoment-room-goto-replied)
      (should (equal (get-text-property (point) 'neoment-message) "$a"))
      (should (neoment-actions-test-after-anchor-p))
      (should (neoment-test-message-p "Found replied message"))
      (should (= (mark t) from)))
    (neoment-actions-test-goto "hello")
    (neoment-room-goto-replied)
    (should (neoment-test-message-p "This message is not replying to another message")))
  ;; The loaded replied message shows an applied edit, whose id it holds:
  ;; the quote shows the edit and going to it lands on $orig.
  (neoment-actions-test
    (neoment-actions-test-msg "$orig" "@alice:s" "edited text" 0
                              :edit-data '(:id "$orig" :timestamp 2))
    (setf (neoment-message-id (neoment-room-get-message (neoment-get-room "!r:s") "$orig"))
          "$e")
    (neoment-actions-test-msg "$b" "@bob:s" "reply" 5
                              :replying-to (neoment-message--create :id "$orig" :sender "@alice:s"
                                                                    :content "original text"))
    (neoment-actions-test-render)
    (goto-char (point-min))
    (should (search-forward "┃ edited text" nil t))
    (neoment-actions-test-goto "reply")
    (neoment-room-goto-replied)
    (should (equal (get-text-property (point) 'neoment-message) "$orig"))
    (should (neoment-test-message-p "Found replied message")))
  ;; Not loaded: one context request, no question, point on the parent
  ;; in the window.
  (neoment-actions-test
    (neoment-actions-test-msg "$b" "@bob:s" "reply" 5
                              :replying-to (neoment-message--create :id "$old" :sender "@alice:s"
                                                                    :content "old"))
    (neoment-actions-test-render)
    (setq neoment-actions-test--http
          (lambda (_) '(:ok ((start . "s1") (end . "e1")
                             (event . ((type . "m.room.message") (event_id . "$old")
                                       (sender . "@alice:s") (origin_server_ts . 1000)
                                       (content . ((body . "old")))))
                             (events_before) (events_after) (state)))))
    (let ((questions nil))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t)))
        (neoment-actions-test-goto "reply")
        (neoment-room-goto-replied))
      (should-not questions)
      (should (equal (mapcar (lambda (r) (plist-get r :url)) neoment-test--requests)
                     '("https://hs.example/_matrix/client/v3/rooms/%21r%3As/context/%24old")))
      (should (equal (get-text-property (point) 'neoment-message) "$old"))
      (should (neoment-room-detached (neoment-get-room "!r:s")))
      (should (neoment-test-message-p "Found replied message"))))
  ;; Not visible: the message, and the buffer does not change.
  (neoment-actions-test
    (neoment-actions-test-msg "$b" "@bob:s" "reply" 5
                              :replying-to (neoment-message--create :id "$gone" :sender "@alice:s"))
    (neoment-actions-test-render)
    (setq neoment-actions-test--http
          (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Event not found"))))
    (neoment-actions-test-goto "reply")
    (let ((from (point))
          (text (buffer-string)))
      (neoment-room-goto-replied)
      (should (neoment-test-message-p
               "The message could not be found or you cannot see it"))
      (should (= (point) from))
      (should (equal (buffer-string) text))
      (should-not (neoment-room-detached (neoment-get-room "!r:s"))))))

(ert-deftest neoment-actions-goto-replied-outside-thread ()
  ;; In a thread buffer, a parent outside the thread is shown in the
  ;; room buffer, which is selected.
  (neoment-actions-test
    (neoment-actions-test-msg "$p" "@alice:s" "parent" 0)
    (neoment-actions-test-msg "$root" "@alice:s" "root" 1 :thread-replies-count 1)
    (neoment-actions-test-msg "$t" "@bob:s" "in thread" 2 :thread-root-id "$root"
                              :replying-to (neoment-message--create :id "$p" :sender "@alice:s"
                                                                    :content "parent"))
    (neoment-actions-test-render)
    (goto-char (point-max))
    (let ((room-buffer (current-buffer))
          (thread (generate-new-buffer "neoment-actions-thread")))
      (unwind-protect
          (progn
            (neoment-room--setup-buffer thread "!r:s" "$root")
            (select-window (split-window))
            (switch-to-buffer thread)
            (neoment-actions-test-render)
            (neoment-actions-test-goto "in thread")
            (neoment-room-goto-replied)
            (should (eq (window-buffer) room-buffer))
            (should (equal (get-text-property (point) 'neoment-message) "$p"))
            (should-not (neoment-test-requests-to "/context/")))
        (kill-buffer thread)))))

;;;; 7.6 Leave and join

(defmacro neoment-actions-test-with-other-buffers (vars &rest body)
  "Run BODY with VARS bound to a thread buffer and another room's buffer.
VARS is (THREAD OTHER): THREAD shows thread $root of !r:s and OTHER
shows !other:s.  Both are killed afterwards if still live."
  (declare (indent 1))
  (let ((thread (car vars)) (other (cadr vars)))
    `(let ((,thread (generate-new-buffer "neoment-actions-test-thread"))
           (,other (generate-new-buffer "neoment-actions-test-other")))
       (unwind-protect
           (progn
             (neoment-room--setup-buffer ,thread "!r:s" "$root")
             (neoment-room--setup-buffer ,other "!other:s")
             ,@body)
         (dolist (b (list ,thread ,other))
           (when (buffer-live-p b) (kill-buffer b)))))))

;; A failing room-removed function does not stop `neoment-api-leave'
;; from forgetting the room and calling its success callback.
(ert-deftest neoment-actions-leave-hook-error ()
  (neoment-actions-test
    (let ((result nil)
          (neoment-client-room-removed-functions
           (list (lambda (_room-id) (error "Boom")) #'neoment-room-kill-buffers)))
      (cl-letf (((symbol-function 'message) #'ignore))
        (neoment-api-leave "!r:s" (lambda (r) (setq result r))))
      (should (equal result '(:ok nil)))
      (should-not (neoment-has-room "!r:s"))
      (should-not (buffer-live-p buffer)))))

(ert-deftest neoment-actions-leave ()
  (let ((neoment-forget-on-leave nil))
    (neoment-actions-test
      (cl-letf (((symbol-function 'y-or-n-p)
                 (lambda (q) (should (equal q "Are you sure you want to leave the room dev? ")) t)))
        (neoment-room-leave))
      (should (neoment-test-message-p "Left room dev"))
      (should-not (neoment-has-room "!r:s"))
      (should (string-suffix-p "/rooms/%21r%3As/leave" (car (neoment-test-request-urls)))))
    (neoment-actions-test
      (setq neoment-actions-test--http (lambda (_) '(:error (:status 404 :error "Not a known room"))))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
        (neoment-room-leave))
      (should (neoment-test-message-p "Removed room dev from list"))
      (should-not (neoment-has-room "!r:s")))
    (neoment-actions-test
      (setq neoment-actions-test--http (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN" :error "No"))))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
        (neoment-room-leave))
      (should (neoment-test-message-p "Left room dev")))
    (neoment-actions-test
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) nil)))
        (neoment-room-leave))
      (should (null neoment-test--requests)))
    ;; Leaving from the room buffer kills its thread buffers; other rooms stay.
    (neoment-actions-test
      (neoment-actions-test-with-other-buffers (thread other)
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
          (neoment-room-leave))
        (should (neoment-test-message-p "Left room dev"))
        (should-not (buffer-live-p buffer))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))))
    ;; Leaving from a thread buffer kills the main room buffer.
    (neoment-actions-test
      (neoment-actions-test-with-other-buffers (thread other)
        (with-current-buffer thread
          (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
            (neoment-room-leave)))
        (should (neoment-test-message-p "Left room dev"))
        (should-not (buffer-live-p thread))
        (should-not (buffer-live-p buffer))
        (should (buffer-live-p other))))
    ;; "Not a known room" kills every buffer of the room.
    (neoment-actions-test
      (setq neoment-actions-test--http (lambda (_) '(:error (:status 404 :error "Not a known room"))))
      (neoment-actions-test-with-other-buffers (thread other)
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
          (neoment-room-leave))
        (should (neoment-test-message-p "Removed room dev from list"))
        (should-not (neoment-has-room "!r:s"))
        (should-not (buffer-live-p buffer))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))))))

(defmacro neoment-actions-test-forget (option &rest body)
  "Run BODY in a room buffer with `neoment-forget-on-leave' set to OPTION.
Every request is left unanswered; `neoment-actions-test-answer' answers
the last one."
  (declare (indent 1))
  `(let ((neoment-forget-on-leave ,option))
     (neoment-actions-test
       (setq neoment-actions-test--http (lambda (_) 'pending))
       ,@body)))

(defun neoment-actions-test-answer (result)
  "Answer the last request with RESULT."
  (funcall (plist-get (car (last neoment-test--requests)) :callback) result))

(defun neoment-actions-test-paths ()
  "Return the room actions requested, such as \"%21r%3As/leave\"."
  (mapcar (lambda (url) (string-remove-prefix
                         "https://hs.example/_matrix/client/v3/rooms/" url))
          (neoment-test-request-urls)))

(defun neoment-actions-test-leave-choosing (key)
  "Leave the room answering its question with KEY, or nil for no answer."
  (cl-letf (((symbol-function 'read-multiple-choice)
             (lambda (prompt choices &rest _)
               (should (equal prompt "Leave the room dev?"))
               (should (equal choices '((?l "Leave") (?f "Leave and forget")
                                        (?c "Cancel"))))
               (assq key choices)))
            ((symbol-function 'y-or-n-p) (lambda (_) (ert-fail "Unexpected y-or-n-p"))))
    (call-interactively #'neoment-room-leave)))

(defun neoment-actions-test-leave-confirming (yes &optional arg)
  "Leave the room with prefix ARG, answering YES to the yes/no question."
  (let ((asked 0)
        (current-prefix-arg arg))
    (cl-letf (((symbol-function 'read-multiple-choice)
               (lambda (&rest _) (ert-fail "Unexpected read-multiple-choice")))
              ((symbol-function 'y-or-n-p)
               (lambda (q)
                 (should (equal q "Are you sure you want to leave the room dev? "))
                 (setq asked (1+ asked))
                 yes)))
      (call-interactively #'neoment-room-leave))
    (should (= asked 1))))

(ert-deftest neoment-actions-api-forget ()
  (neoment-actions-test
    (let (results)
      (dolist (answer '((:ok nil) (:error (:status 429 :error "Too Many Requests"))))
        (setq neoment-actions-test--http (lambda (_) answer))
        (neoment-api-forget "!r:s" (lambda (r) (push r results)))
        (should (equal (car results) answer))))
    (should (equal (neoment-actions-test-paths) '("%21r%3As/forget" "%21r%3As/forget")))
    (should (eq (plist-get (car neoment-test--requests) :method) 'post))
    (should (neoment-has-room "!r:s"))
    (should (buffer-live-p buffer)))
  ;; The body sent is an empty object.
  (let ((neoment--client nil)
        (neoment-http-backend 'url)
        sent)
    (neoment-test-new-client)
    (cl-letf (((symbol-function 'neoment-http--url)
               (lambda (&rest args) (setq sent args) nil)))
      (neoment-api-forget "!r:s" #'ignore))
    (should (equal (seq-take sent 2)
                   '(post "https://hs.example/_matrix/client/v3/rooms/%21r%3As/forget")))
    (should (equal (nth 3 sent) "{}"))))

(ert-deftest neoment-actions-leave-only ()
  (neoment-actions-test-forget 'ask
    (neoment-actions-test-leave-choosing ?l)
    (neoment-actions-test-answer '(:ok nil))
    (should (equal (neoment-actions-test-paths) '("%21r%3As/leave")))
    (should (neoment-test-message-p "Left room dev")))
  (neoment-actions-test-forget nil
    (neoment-actions-test-leave-confirming t)
    (neoment-actions-test-answer '(:ok nil))
    (should (equal (neoment-actions-test-paths) '("%21r%3As/leave")))
    (should (neoment-test-message-p "Left room dev"))))

(ert-deftest neoment-actions-leave-and-forget ()
  (neoment-actions-test-forget 'ask
    (neoment-actions-test-leave-choosing ?f)
    ;; Nothing is forgotten before the leave is answered.
    (should (equal (neoment-actions-test-paths) '("%21r%3As/leave")))
    (should (neoment-has-room "!r:s"))
    (neoment-actions-test-answer '(:ok nil))
    (should (equal (neoment-actions-test-paths) '("%21r%3As/leave" "%21r%3As/forget")))
    ;; The room is gone while the forget is pending.
    (should-not (neoment-has-room "!r:s"))
    (should-not (buffer-live-p buffer))
    (should-not neoment-test--messages)
    (neoment-actions-test-answer '(:ok nil))
    (should (equal neoment-test--messages '("[Neoment] Left and forgot room dev")))))

(ert-deftest neoment-actions-leave-cancelled ()
  (dolist (key '(?c nil))
    (neoment-actions-test-forget 'ask
      (neoment-actions-test-leave-choosing key)
      (should-not neoment-test--requests)
      (should (neoment-has-room "!r:s"))))
  (neoment-actions-test-forget t
    (neoment-actions-test-leave-confirming nil)
    (should-not neoment-test--requests)
    (should (neoment-has-room "!r:s"))))

(ert-deftest neoment-actions-leave-forget-without-asking ()
  ;; (OPTION . PREFIX-ARGUMENT)
  (pcase-dolist (`(,option . ,arg) '((t) (t . (4)) (nil . (4)) (ask . (4))))
    (neoment-actions-test-forget option
      (neoment-actions-test-leave-confirming t arg)
      (neoment-actions-test-answer '(:ok nil))
      (neoment-actions-test-answer '(:ok nil))
      (should (equal (neoment-actions-test-paths) '("%21r%3As/leave" "%21r%3As/forget")))
      (should (neoment-test-message-p "Left and forgot room dev")))))

(ert-deftest neoment-actions-leave-errors-and-forget ()
  ;; M_FORBIDDEN counts as a successful leave.
  (neoment-actions-test-forget 'ask
    (neoment-actions-test-leave-choosing ?f)
    (neoment-actions-test-answer '(:error (:status 403 :errcode "M_FORBIDDEN" :error "No")))
    (should (equal (neoment-actions-test-paths) '("%21r%3As/leave" "%21r%3As/forget"))))
  ;; After any other error nothing is forgotten.
  (pcase-dolist (`(,err . ,message)
                 '(((:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too Many Requests")
                    . "Error leaving room: Too Many Requests")
                   ((:status 404 :error "Not a known room")
                    . "Removed room dev from list")))
    (neoment-actions-test-forget 'ask
      (neoment-actions-test-leave-choosing ?f)
      (neoment-actions-test-answer (list :error err))
      (should (equal (neoment-actions-test-paths) '("%21r%3As/leave")))
      (should (equal neoment-test--messages (list (concat "[Neoment] " message)))))))

(ert-deftest neoment-actions-leave-forget-fails ()
  (neoment-actions-test-forget 'ask
    (neoment-actions-test-leave-choosing ?f)
    (neoment-actions-test-answer '(:ok nil))
    (neoment-actions-test-answer
     '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too Many Requests")))
    (let ((message "[Neoment] Left room dev, but could not forget it: Too Many Requests"))
      (should (equal neoment-test--messages (list message)))
      (should (eq (neoment-test-message-level message) 'error)))
    ;; Not retried, and the room stays removed.
    (should (= (length neoment-test--requests) 2))
    (should-not (neoment-has-room "!r:s"))))

(ert-deftest neoment-actions-join ()
  (neoment-actions-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        ;; Existing DM.
        (let ((dm (neoment-get-room "!dm:s")))
          (puthash "@me:s" t (neoment-room-members dm))
          (puthash "@bob:s" t (neoment-room-members dm)))
        (neoment-join "@bob:s")
        (should (neoment-test-message-p "Opening existing DM with @bob:s"))
        (should (equal (car opened) "!dm:s"))
        (should (null neoment-test--requests))
        ;; New DM.
        (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!new:s")))))
        (neoment-join "@carol:s")
        (should (neoment-test-message-p "Creating DM with @carol:s..."))
        (should (neoment-test-message-p "Created DM with @carol:s"))
        (should (equal (plist-get (car neoment-test--requests) :json)
                       '((invite . ["@carol:s"]) (is_direct . t) (preset . "trusted_private_chat"))))
        (should (string-suffix-p "/_matrix/client/v3/createRoom"
                                 (plist-get (car neoment-test--requests) :url)))
        (should (equal (neoment-json-encode (plist-get (car neoment-test--requests) :json))
                       "{\"invite\":[\"@carol:s\"],\"is_direct\":true,\"preset\":\"trusted_private_chat\"}"))
        (should (equal (car opened) "!new:s"))
        ;; Already joined id and alias.
        (neoment-join "!r:s")
        (should (neoment-test-message-p "Room !r:s already joined. Opening..."))
        (setf (neoment-room-aliases room) '("#dev:s"))
        (neoment-join "#dev:s")
        (should (neoment-test-message-p "Room #dev:s already joined. Opening..."))
        ;; Join new alias with via.
        (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!emacs:matrix.org")))))
        (neoment-join "#emacs:matrix.org")
        (let ((req (car (last neoment-test--requests))))
          (should (string-suffix-p "/join/%23emacs%3Amatrix.org" (plist-get req :url)))
          (should (equal (plist-get req :query) '((via "s" "matrix.org")))))
        (should (neoment-test-message-p "Successfully joined room #emacs:matrix.org"))
        (should (equal (car opened) "!emacs:matrix.org"))
        (setq neoment-actions-test--http (lambda (_) '(:error (:status 404 :error "No such room"))))
        (neoment-join "#nope:s")
        (should (neoment-test-message-p "Failed to join room #nope:s: No such room")))))
  (let ((neoment--client nil))
    (neoment-test-with-messages
      (neoment-join "#x:s")
      (should (neoment-test-message-p "Not logged in")))))

(ert-deftest neoment-actions-join-minibuffer-busy ()
  (neoment-actions-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened)))
                ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        ;; New DM.
        (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!new:s")))))
        (neoment-join "@carol:s")
        (should (neoment-test-message-p "Created DM with @carol:s"))
        (should (neoment-test-message-p
                 "@carol:s not opened: minibuffer is busy; open it from the room list"))
        ;; Room join.
        (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!emacs:matrix.org")))))
        (neoment-join "#emacs:matrix.org")
        (should (neoment-test-message-p "Successfully joined room #emacs:matrix.org"))
        (should (neoment-test-message-p
                 "#emacs:matrix.org not opened: minibuffer is busy; open it from the room list")))
      (should-not opened))))

;;;; Direct message by name

(defmacro neoment-actions-test-dm (answers &rest body)
  "Run BODY answering `completing-read' with ANSWERS, in turn.
Prompts are recorded in `prompts', oldest first; deferred functions run
at once and opened rooms are pushed to `opened'."
  (declare (indent 1))
  `(let ((answers ,answers)
         (prompts nil)
         (opened nil))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt collection &rest _)
                  (setq prompts (append prompts
                                        (list (list prompt (all-completions "" collection)))))
                  (if answers (pop answers) (ert-fail (list "Unexpected prompt" prompt)))))
               ((symbol-function 'neoment--defer)
                (lambda (fn &rest args) (apply fn args)))
               ((symbol-function 'neoment-rooms-open-room)
                (lambda (id &optional _) (push id opened))))
       ,@body)))

(defun neoment-actions-test-directory (results &optional create)
  "Return a handler answering user directory searches with RESULTS.
RESULTS is a list of user ids.  `createRoom' is answered with CREATE."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (cond
       ((string-search "/user_directory/search" url)
        (list :ok `((limited . :false)
                    (results . ,(mapcar (lambda (id) `((user_id . ,id))) results)))))
       ((string-search "/createRoom" url) create)
       (t 'pending)))))

(ert-deftest neoment-actions-direct-message-opens-existing ()
  (neoment-actions-test
    (let ((dm (neoment-get-room "!dm:s")))
      (puthash "@me:s" t (neoment-room-members dm))
      (puthash "@bob:s" t (neoment-room-members dm)))
    (setq neoment-actions-test--http (neoment-actions-test-directory '("@bob:s")))
    (neoment-actions-test-dm '("bob" "@bob:s")
      (call-interactively #'neoment-direct-message)
      (should (equal (mapcar #'car prompts)
                     '("Direct message (user id or name): " "Direct message: ")))
      ;; The members of small rooms are offered at the first prompt.
      (should (member "@bob:s" (cadr (car prompts))))
      (should (equal (cadr (nth 1 prompts)) '("@bob:s")))
      (should (equal opened '("!dm:s"))))
    (should (equal (mapcar (lambda (r) (alist-get 'search_term (plist-get r :json)))
                           neoment-test--requests)
                   '("bob")))
    (should (neoment-test-message-p "Opening existing DM with @bob:s"))
    (should-not (neoment-test-requests-to "/createRoom"))))

(ert-deftest neoment-actions-direct-message-creates ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (neoment-actions-test-directory '("@carol:s") '(:ok ((room_id . "!new:s")))))
    (neoment-actions-test-dm '("carol" "@carol:s")
      (call-interactively #'neoment-direct-message))
    (let ((create (car (neoment-test-requests-to "/createRoom"))))
      (should (equal (neoment-json-encode (plist-get create :json))
                     "{\"invite\":[\"@carol:s\"],\"is_direct\":true,\"preset\":\"trusted_private_chat\"}")))
    (should (neoment-test-message-p "Created DM with @carol:s"))))

(ert-deftest neoment-actions-direct-message-id-not-searched ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (neoment-actions-test-directory '("@bob:s") '(:ok ((room_id . "!new:s")))))
    (neoment-actions-test-dm '(" @bob:s ")
      (call-interactively #'neoment-direct-message))
    (should-not (neoment-test-requests-to "/user_directory/search"))
    (should (neoment-test-requests-to "/createRoom"))))

(ert-deftest neoment-actions-direct-message-blank-and-invalid-pick ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (neoment-actions-test-directory '("@bob:s") '(:ok ((room_id . "!new:s")))))
    (neoment-actions-test-dm '("   " "bob" "dave")
      (call-interactively #'neoment-direct-message)
      (should-not neoment-test--requests)
      (call-interactively #'neoment-direct-message))
    (should (neoment-test-message-p "Not a user id: dave"))
    (should-not (neoment-test-requests-to "/createRoom"))))

(ert-deftest neoment-actions-direct-message-logged-out ()
  (let ((neoment--client nil))
    (neoment-test-with-messages
      (neoment-test-with-http (lambda (_) 'pending)
        (neoment-actions-test-dm nil
          (call-interactively #'neoment-direct-message))
        (should (neoment-test-message-p "Not logged in"))
        (should-not neoment-test--requests)))))

(ert-deftest neoment-actions-direct-message-entry-points ()
  (require 'neoment)
  (should (eq (cadr (memq :command (flatten-tree (transient-get-suffix 'neoment-menu "m"))))
              'neoment-direct-message))
  (should (member "Direct message" (flatten-tree (transient-get-suffix 'neoment-menu "m"))))
  (should (eq (cdr (assoc "direct_message" neoment-subcommands)) 'neoment-direct-message))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-direct-message)
               (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "direct_message"))
    (should called)))

;;;; Knocking

(defun neoment-actions-test-route (routes)
  "Return an HTTP handler answering by URL.
ROUTES is a list of (SUBSTRING . RESULT); the first SUBSTRING found
in the request URL gives the result."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (or (cdr (seq-find (lambda (route) (string-search (car route) url)) routes))
          (error "Unexpected request %s" url)))))

(defun neoment-actions-test-requests-to (substring)
  "Return the captured requests whose URL contains SUBSTRING."
  (seq-filter (lambda (r) (string-search substring (plist-get r :url)))
              neoment-test--requests))

(ert-deftest neoment-actions-knock-request ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!club:s")))))
    ;; With a reason.
    (let (result)
      (neoment-api-knock "#club:s" "Hi, I'm Ann" nil (lambda (r) (setq result r)))
      (let ((req (car (last neoment-test--requests))))
        (should (eq (plist-get req :method) 'post))
        (should (string-suffix-p "/_matrix/client/v3/knock/%23club%3As" (plist-get req :url)))
        (should (equal (plist-get req :query) '((via "s" "matrix.org"))))
        (should (equal (plist-get req :json) '((reason . "Hi, I'm Ann")))))
      (should (equal result '(:ok "!club:s")))
      (should (neoment-room-knocked-p "!club:s"))
      (should (equal (neoment-knocked-room-name "!club:s") "#club:s")))
    ;; Without a reason: no `:json' is passed (`neoment-http-request'
    ;; then sends `{}', see `neoment-actions-knock-empty-body').
    (dolist (reason '("" nil))
      (neoment-api-knock "!r2:s" reason '("other.org") #'ignore)
      (let ((req (car (last neoment-test--requests))))
        (should (string-suffix-p "/knock/%21r2%3As" (plist-get req :url)))
        (should (equal (plist-get req :query) '((via "s" "matrix.org" "other.org"))))
        (should-not (plist-get req :json))))
    ;; A failed knock records nothing.
    (setq neoment-actions-test--http
          (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN"
                                :error "You are banned from the room"))))
    (let (result)
      (neoment-api-knock "#bad:s" nil nil (lambda (r) (setq result r)))
      (should (plist-get result :error)))
    (should (equal (neoment-knocked-room-ids) '("!club:s")))))

(ert-deftest neoment-actions-knock-empty-body ()
  ;; The bytes sent: `{}' without a reason, the reason object with one.
  (let ((real (symbol-function 'neoment-http-request)))
    (neoment-actions-test
      (let (bodies)
        (cl-letf (((symbol-function 'neoment-http-request) real)
                  ((symbol-function 'neoment-http-backend) (lambda () 'url))
                  ((symbol-function 'neoment-http--url)
                   (lambda (_method _url _headers body &rest _) (push body bodies) nil))
                  ((symbol-function 'neoment-http--register) #'ignore))
          (neoment-api-knock "!r2:s" "" nil #'ignore)
          (neoment-api-knock "!r2:s" "Hi" nil #'ignore))
        (setq bodies (nreverse bodies))
        (should (equal (car bodies) "{}"))
        (should (equal (alist-get 'reason (neoment-json-decode (cadr bodies))) "Hi"))))))

(ert-deftest neoment-actions-knock-keeps-synced-name ()
  ;; Sync recorded the knock with the real name before the response.
  (neoment-actions-test
    (neoment-client-set-knocked "!club:s" "Club")
    (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!club:s")))))
    (neoment-api-knock "#club:s" nil nil #'ignore)
    (should (equal (neoment-knocked-room-name "!club:s") "Club"))))

(ert-deftest neoment-actions-room-summary-request ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (lambda (_) (list :ok (neoment-json-decode
                                 "{\"room_id\":\"!club:s\",\"join_rule\":\"knock\"}"))))
    (let (result)
      (neoment-api-room-summary "#club:s" nil (lambda (r) (setq result r)))
      (let ((req (car (last neoment-test--requests))))
        (should (memq (plist-get req :method) '(nil get)))
        (should (string-suffix-p "/_matrix/client/v1/room_summary/%23club%3As"
                                 (plist-get req :url)))
        (should (equal (plist-get req :query) '((via "s" "matrix.org")))))
      (should (equal (alist-get 'join_rule (plist-get result :ok)) "knock")))))

(ert-deftest neoment-actions-timestamp-to-event-request ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (lambda (_) '(:ok ((event_id . "$e") (origin_server_ts . 1793664001000)))))
    (let (result)
      (neoment-api-timestamp-to-event "!r:s" 1793664000000 "f" (lambda (r) (setq result r)))
      (let ((req (car (last neoment-test--requests))))
        (should (memq (plist-get req :method) '(nil get)))
        (should (string-suffix-p "/_matrix/client/v1/rooms/%21r%3As/timestamp_to_event"
                                 (plist-get req :url)))
        (should (equal (plist-get req :query) '((ts . "1793664000000") (dir . "f")))))
      (should (equal result '(:ok ("$e" . 1793664001000)))))
    ;; Errors are passed unchanged.
    (setq neoment-actions-test--http
          (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND" :error "none"))))
    (let (result)
      (neoment-api-timestamp-to-event "!r:s" 5 "b" (lambda (r) (setq result r)))
      (should (equal (plist-get (car (last neoment-test--requests)) :query)
                     '((ts . "5") (dir . "b"))))
      (should (equal result '(:error (:status 404 :errcode "M_NOT_FOUND" :error "none")))))
    ;; An answer without an event id is an error.
    (setq neoment-actions-test--http (lambda (_) '(:ok ((origin_server_ts . 5)))))
    (let (result)
      (neoment-api-timestamp-to-event "!r:s" 5 "f" (lambda (r) (setq result r)))
      (should (equal result '(:error (:error "No event in the answer")))))))

(ert-deftest neoment-actions-thread-api-requests ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok ((chunk)))))
    (let (result)
      (neoment-api-room-threads "!r:s" "all" nil (lambda (r) (setq result r)))
      (let ((req (car (last neoment-test--requests))))
        (should (memq (plist-get req :method) '(nil get)))
        (should (equal (plist-get req :url)
                       "https://hs.example/_matrix/client/v1/rooms/%21r%3As/threads"))
        (should (equal (plist-get req :query) '((include . "all") (limit . "50")))))
      (should (equal result '(:ok ((chunk))))))
    (neoment-api-room-threads "!r:s" "participated" "n1" #'ignore)
    (should (equal (plist-get (car (last neoment-test--requests)) :query)
                   '((include . "participated") (limit . "50") (from . "n1"))))
    (neoment-api-thread-replies "!r:s" "$root" nil #'ignore)
    (let ((req (car (last neoment-test--requests))))
      (should (memq (plist-get req :method) '(nil get)))
      (should (equal (plist-get req :url)
                     (concat "https://hs.example/_matrix/client/v1/rooms/%21r%3As"
                             "/relations/%24root/m.thread")))
      (should (equal (plist-get req :query) '((dir . "b") (limit . "50")))))
    (let ((neoment-thread-page-size 7))
      (neoment-api-thread-replies "!r:s" "$root" "t2" #'ignore))
    (should (equal (plist-get (car (last neoment-test--requests)) :query)
                   '((dir . "b") (limit . "7") (from . "t2"))))))

(ert-deftest neoment-actions-knock-command ()
  ;; Logged out: nothing is sent.
  (let ((neoment--client nil))
    (neoment-test-with-messages
      (neoment-test-with-http (lambda (_) (error "No request expected"))
        (neoment-knock "#club:s" "")
        (should (neoment-test-message-p "Not logged in"))
        (should-not neoment-test--requests))))
  (neoment-actions-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        ;; Already joined id and alias: opened, no knock.
        (neoment-knock "!r:s" "")
        (should (neoment-test-message-p "Room !r:s already joined. Opening..."))
        (should (equal (car opened) "!r:s"))
        (setf (neoment-room-aliases room) '("#dev:s"))
        (neoment-knock "#dev:s" "")
        (should (neoment-test-message-p "Room #dev:s already joined. Opening..."))
        (should (equal (car opened) "!r:s"))
        (should-not neoment-test--requests)
        ;; Success.
        (setq neoment-actions-test--http (lambda (_) '(:ok ((room_id . "!club:s")))))
        (neoment-knock "#club:s" "Hi")
        (should (equal (length (neoment-actions-test-requests-to "/knock/")) 1))
        (should-not (neoment-actions-test-requests-to "/join/"))
        (should (neoment-test-message-p
                 "Knocked on #club:s; you'll be invited once a member accepts"))
        (should (neoment-room-knocked-p "!club:s"))
        ;; Refused.
        (setq neoment-actions-test--http
              (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN"
                                    :error "You are banned from the room"))))
        (neoment-knock "#ban:s" "")
        (should (eq (neoment-test-message-level
                     "[Neoment] Failed to knock on room #ban:s: You are banned from the room")
                    'error))
        (should (equal (neoment-knocked-room-ids) '("!club:s")))))))

(ert-deftest neoment-actions-knock-command-rejects-targets ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) (error "No request expected")))
    ;; Empty target.
    (dolist (target '("" "  "))
      (neoment-knock target "")
      (should (eq (neoment-test-message-level
                   "[Neoment] Enter a room id or alias to knock on")
                  'error)))
    ;; A user id.
    (neoment-knock "@bob:s" "")
    (should (eq (neoment-test-message-level
                 "[Neoment] Cannot knock on the user @bob:s; enter a room id or alias")
                'error))
    ;; Already invited: accept the invite instead.
    (neoment-get-invited-room "!inv:s")
    (neoment-knock "!inv:s" "")
    (should (neoment-test-message-p
             "You are already invited to !inv:s; accept the invite instead of knocking"))
    (should-not neoment-test--requests)
    (should-not (neoment-knocked-room-ids))))

(defconst neoment-actions-test-forbidden
  '(:error (:status 403 :errcode "M_FORBIDDEN" :error "You are not invited"))
  "A refused join.")

(defun neoment-actions-test-summary (join-rule)
  "Return a successful room summary result with JOIN-RULE."
  (list :ok `((room_id . "!club:s") (join_rule . ,join-rule))))

(defmacro neoment-actions-test-join-knock (routes answer &rest body)
  "Run BODY after `neoment-join' of #club:s answered by ROUTES.
ANSWER is the answer to the knock question.  In BODY, `asked' is the
list of questions asked, newest first, and `opened' the rooms opened."
  (declare (indent 2))
  `(neoment-actions-test
     (let ((asked nil) (opened nil))
       (setq neoment-actions-test--http (neoment-actions-test-route ,routes))
       (cl-letf (((symbol-function 'neoment--defer)
                  (lambda (fn &rest args) (apply fn args)))
                 ((symbol-function 'y-or-n-p)
                  (lambda (prompt) (push prompt asked) ,answer))
                 ((symbol-function 'read-string)
                  (lambda (prompt &rest _) (push prompt asked) ""))
                 ((symbol-function 'neoment-rooms-open-room)
                  (lambda (id &optional _) (push id opened))))
         (neoment-join "#club:s"))
       ,@body)))

(ert-deftest neoment-actions-join-knock-room-knocks ()
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . ,(neoment-actions-test-summary "knock"))
        ("/knock/" . (:ok ((room_id . "!club:s")))))
      t
    (should (equal (reverse asked)
                   '("This room requires knocking. Knock? " "Reason (optional): ")))
    (let ((summary (car (neoment-actions-test-requests-to "/room_summary/"))))
      (should (string-suffix-p "/room_summary/%23club%3As" (plist-get summary :url)))
      (should (equal (plist-get summary :query) '((via "s" "matrix.org")))))
    (let ((knock (car (neoment-actions-test-requests-to "/knock/"))))
      (should (string-suffix-p "/knock/%23club%3As" (plist-get knock :url)))
      (should-not (plist-get knock :json)))
    (should (neoment-test-message-p
             "Knocked on #club:s; you'll be invited once a member accepts"))
    (should-not (seq-some (lambda (m) (string-search "Failed to join" m))
                          neoment-test--messages))))

(ert-deftest neoment-actions-join-knock-declined ()
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . ,(neoment-actions-test-summary "knock")))
      nil
    (should (equal asked '("This room requires knocking. Knock? ")))
    (should-not (neoment-actions-test-requests-to "/knock/"))
    (should (neoment-test-message-p "Failed to join room #club:s: You are not invited"))))

(ert-deftest neoment-actions-join-invite-only-asks-nothing ()
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . ,(neoment-actions-test-summary "invite")))
      t
    (should-not asked)
    (should-not (neoment-actions-test-requests-to "/knock/"))
    (should (neoment-test-message-p "Failed to join room #club:s: You are not invited"))))

(ert-deftest neoment-actions-join-summary-unavailable ()
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . (:error (:status 404 :errcode "M_UNRECOGNIZED"
                                     :error "Unrecognized request"))))
      t
    (should-not asked)
    (should-not (neoment-actions-test-requests-to "/knock/"))
    (should (neoment-test-message-p "Failed to join room #club:s: You are not invited"))))

(ert-deftest neoment-actions-join-other-error-no-summary ()
  (neoment-actions-test-join-knock
      '(("/join/" . (:error (:status 404 :errcode "M_NOT_FOUND" :error "No such room"))))
      t
    (should-not asked)
    (should-not (neoment-actions-test-requests-to "/room_summary/"))
    (should (neoment-test-message-p "Failed to join room #club:s: No such room"))))

(ert-deftest neoment-actions-join-knock-restricted ()
  ;; Member of an allowed room: the join succeeds, no summary or knock.
  (neoment-actions-test-join-knock
      '(("/join/" . (:ok ((room_id . "!club:s")))))
      t
    (should-not asked)
    (should-not (neoment-actions-test-requests-to "/room_summary/"))
    (should-not (neoment-actions-test-requests-to "/knock/"))
    (should (neoment-test-message-p "Successfully joined room #club:s"))
    (should (equal opened '("!club:s"))))
  ;; Not a member of an allowed room: the knock is offered.
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . ,(neoment-actions-test-summary "knock_restricted")))
      nil
    (should (equal asked '("This room requires knocking. Knock? ")))))

(ert-deftest neoment-actions-join-banned-asks-nothing ()
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . (:ok ((room_id . "!club:s") (join_rule . "knock")
                                  (membership . "ban")))))
      t
    (should-not asked)
    (should-not (neoment-actions-test-requests-to "/knock/"))
    (should (neoment-test-message-p "Failed to join room #club:s: You are not invited"))))

(ert-deftest neoment-actions-join-already-knocked ()
  ;; Known from the summary's membership.
  (neoment-actions-test-join-knock
      `(("/join/" . ,neoment-actions-test-forbidden)
        ("/room_summary/" . (:ok ((room_id . "!club:s") (join_rule . "knock")
                                  (membership . "knock")))))
      t
    (should-not asked)
    (should-not (neoment-actions-test-requests-to "/knock/"))
    (should (neoment-test-message-p
             "You already knocked on #club:s; waiting for a member to accept"))
    (should-not (seq-some (lambda (m) (string-search "Failed to join" m))
                          neoment-test--messages)))
  ;; Known from the local knocked rooms.
  (neoment-actions-test
    (neoment-client-set-knocked "!club:s" "Club")
    (setq neoment-actions-test--http
          (neoment-actions-test-route
           `(("/join/" . ,neoment-actions-test-forbidden)
             ("/room_summary/" . ,(neoment-actions-test-summary "knock")))))
    (cl-letf (((symbol-function 'neoment--defer)
               (lambda (&rest _) (error "No question expected"))))
      (neoment-join "#club:s"))
    (should (neoment-test-message-p
             "You already knocked on #club:s; waiting for a member to accept"))))

(ert-deftest neoment-actions-join-knock-prompt-deferred ()
  (neoment-actions-test
    (let ((deferred nil) (asked nil))
      (setq neoment-actions-test--http
            (neoment-actions-test-route
             `(("/join/" . ,neoment-actions-test-forbidden)
               ("/room_summary/" . ,(neoment-actions-test-summary "knock"))
               ("/knock/" . (:ok ((room_id . "!club:s")))))))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (fn &rest args) (push (cons fn args) deferred)))
                ((symbol-function 'y-or-n-p)
                 (lambda (prompt) (push prompt asked) t))
                ((symbol-function 'read-string)
                 (lambda (prompt &rest _) (push prompt asked) "")))
        (neoment-join "#club:s")
        ;; Nothing was asked from the HTTP callback.
        (should (= (length deferred) 1))
        (should-not asked)
        (should-not (neoment-actions-test-requests-to "/knock/"))
        ;; The command loop runs the deferred question.
        (apply (caar deferred) (cdar deferred))
        (should (equal (reverse asked)
                       '("This room requires knocking. Knock? " "Reason (optional): ")))
        (should (neoment-actions-test-requests-to "/knock/"))))))

(ert-deftest neoment-actions-join-knock-prompt-fails ()
  ;; The question cannot be asked (e.g. a minibuffer is active) or the
  ;; user quits: the join error is shown with a hint.
  (dolist (answer '((error "Command attempted to use minibuffer while in minibuffer")
                    (quit)))
    (neoment-actions-test
      (setq neoment-actions-test--http
            (neoment-actions-test-route
             `(("/join/" . ,neoment-actions-test-forbidden)
               ("/room_summary/" . ,(neoment-actions-test-summary "knock")))))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (fn &rest args) (apply fn args)))
                ((symbol-function 'y-or-n-p)
                 (lambda (_) (signal (car answer) (cdr answer)))))
        (neoment-join "#club:s"))
      (should-not (neoment-actions-test-requests-to "/knock/"))
      (should (eq (neoment-test-message-level
                   (concat "[Neoment] Failed to join room #club:s: You are not invited"
                           " (run M-x neoment-knock to knock)"))
                  'error)))))

;;;; 7.7 Keys

(ert-deftest neoment-actions-key-bindings ()
  (pcase-dolist (`(,key . ,command)
                 '(("RET" . neoment-room-compose) ("r" . neoment-room-reply)
                   ("e" . neoment-room-edit) ("t" . neoment-room-open-thread)
                   ("n" . neoment-room-next-message) ("p" . neoment-room-previous-message)
                   ("a" . neoment-room-react-emoji) ("A" . neoment-room-react-text)
                   ("d" . neoment-room-redact) ("w" . neoment-room-forward)
                   ("R" . neoment-room-goto-replied) ("m" . neoment-room-set-read-marker)
                   ("V" . neoment-room-show-event) ("W" . neoment-room-show-read-receipts)
                   ("TAB" . neoment-room-toggle-reply-quote)
                   ("x" . neoment-room-toggle-pin) ("v" . neoment-room-list-pinned)
                   ("M-t" . neoment-room-list-threads)
                   ("!" . neoment-room-report)
                   ("P" . neoment-room-load-previous)
                   (">" . neoment-room-load-newer) ("." . neoment-room-goto-live)
                   ("L" . neoment-room-leave) ("o" . neoment-room-open-attachment)
                   ("s" . neoment-room-save-attachment) ("u" . neoment-room-upload)
                   ("U" . neoment-room-upload-clipboard-image) ("z" . neoment-room-toggle-image-zoom)
                   ("O" . neoment-room-open-attachment-with)
                   ("i" . neoment-room-show-info) ("N" . neoment-room-notification-settings)
                   ("f" . neoment-pick-room) ("F" . neoment-pick-open-room)
                   ("l" . neoment-toggle-rooms-list) ("q" . neoment-room-quit)
                   ("g" . revert-buffer) ("?" . describe-mode)
                   ("/" . neoment-search)
                   ("I" . neoment-room-invite) ("K" . neoment-room-kick)
                   ("B" . neoment-room-ban) ("+" . neoment-room-set-power-level)
                   ("h" . neoment-room-ignore-user)
                   ("M" . neoment-room-menu)))
    (should (eq (keymap-lookup neoment-room-mode-map key) command))))

;; Read a suffix's command from `transient-get-suffix' by key.  The
;; suffix's shape depends on the transient version: newer ones give
;; (CLASS :key ... :command C), 0.4.x (Emacs 29.1) gives
;; (LEVEL CLASS (:key ... :command C)); `flatten-tree' reads both.
(defun neoment-actions-test-menu-command (key)
  "Return the command of the `neoment-room-menu' suffix on KEY."
  (cadr (memq :command
              (flatten-tree (transient-get-suffix 'neoment-room-menu key)))))

(ert-deftest neoment-room-menu-covers-room-keys ()
  (let ((map (copy-keymap neoment-room-mode-map))
        (bindings nil))
    (set-keymap-parent map nil)
    (map-keymap (lambda (event command)
                  (push (cons (key-description (vector event)) command)
                        bindings))
                map)
    (should bindings)
    (pcase-dolist (`(,key . ,command) bindings)
      (unless (or (equal key "M") (not (symbolp command)))
        (ert-info ((format "%s runs %s" key command))
          (should (eq (neoment-actions-test-menu-command key) command)))))))

(ert-deftest neoment-room-menu-upgrade-keys ()
  (should (eq (neoment-actions-test-menu-command "]") 'neoment-room-goto-replacement))
  (should (eq (neoment-actions-test-menu-command "[") 'neoment-room-goto-predecessor))
  (should (memq 'neoment-room--may-goto-replacement-p
                (flatten-tree (transient-get-suffix 'neoment-room-menu "]"))))
  (should (memq 'neoment-room--may-goto-predecessor-p
                (flatten-tree (transient-get-suffix 'neoment-room-menu "[")))))

(ert-deftest neoment-room-menu-player-key ()
  (should (eq (neoment-actions-test-menu-command "M") 'neoment-player-menu)))

;;;; Reports

(defmacro neoment-actions-test-reporting (answers &rest body)
  "Run BODY answering `y-or-n-p' with :yn and `read-string' with :string of ANSWERS.
The questions asked are bound to `asked' and the reasons read to
`read', newest first."
  (declare (indent 1))
  `(let ((asked nil) (read nil) (answers ,answers))
     (cl-letf (((symbol-function 'y-or-n-p)
                (lambda (q) (push q asked) (plist-get answers :yn)))
               ((symbol-function 'read-string)
                (lambda (p &rest _) (push p read) (or (plist-get answers :string) "")))
               ((symbol-function 'completing-read)
                (lambda (prompt &rest _) (push prompt read) (plist-get answers :choice))))
       ,@body)))

(ert-deftest neoment-actions-report-message ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok nil)))
    (neoment-actions-test-msg "$p" "@bob:s" "buy cheap pills" 0)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "buy cheap pills")
    (neoment-actions-test-reporting '(:yn t :string "spam")
      (call-interactively (keymap-lookup neoment-room-mode-map "!"))
      (should (equal asked '("Report the message \"buy cheap pills\" from Bob (@bob:s) to your homeserver admins? ")))
      (should (equal read '("Reason for reporting this message (optional): "))))
    (let ((req (car neoment-test--requests)))
      (should (= (length neoment-test--requests) 1))
      (should (eq (plist-get req :method) 'post))
      (should (string-suffix-p "/rooms/%21r%3As/report/%24p" (plist-get req :url)))
      (should (equal (plist-get req :json) '((reason . "spam")))))
    (should (neoment-test-message-p "Reported the message to your homeserver admins"))))

(ert-deftest neoment-actions-report-message-without-reason ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok nil)))
    (neoment-actions-test-msg "$p" "@bob:s" "buy cheap pills" 0)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "buy cheap pills")
    (neoment-actions-test-reporting '(:yn t :string "")
      (neoment-room-report))
    (should-not (plist-get (car neoment-test--requests) :json))))

(ert-deftest neoment-actions-report-edited-message-sends-original-id ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok nil)))
    ;; An applied edit: the message holds the edit's id, and its
    ;; `edit-data' the original's, as `neoment-events--apply-edit' sets.
    (neoment-actions-test-msg "$orig" "@bob:s" "edited text" 0
                              :edit-data '(:id "$orig" :timestamp 2))
    (setf (neoment-message-id (neoment-room-get-message room "$orig")) "$edit")
    (neoment-actions-test-render)
    (neoment-actions-test-goto "edited text")
    (neoment-actions-test-reporting '(:yn t :string "")
      (neoment-room-report))
    (should (string-suffix-p "/report/%24orig"
                             (plist-get (car neoment-test--requests) :url)))))

(ert-deftest neoment-actions-report-own-message-refused ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "mine")
    (neoment-actions-test-reporting '(:yn t)
      (neoment-room-report)
      (should-not asked)
      (should-not read))
    (should (neoment-test-message-p "You cannot report your own message"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-report-no-message ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (goto-char (point-min))
    (neoment-actions-test-reporting '(:yn t)
      (neoment-room-report)
      (should-not asked))
    (should (neoment-test-message-p "No message under the cursor"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-report-declined ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (neoment-actions-test-reporting '(:yn nil)
      (neoment-room-report)
      (should (equal asked '("Report the message \"hello\" from Alice (@alice:s) to your homeserver admins? ")))
      (should-not read))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-report-long-message-preview ()
  (neoment-actions-test
    (neoment-actions-test-msg "$l" "@bob:s" (concat (make-string 100 ?x) "\nsecond") 0)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "xxxx")
    (neoment-actions-test-reporting '(:yn nil)
      (neoment-room-report)
      (should (equal asked
                     (list (format "Report the message \"%s…\" from Bob (@bob:s) to your homeserver admins? "
                                   (make-string 39 ?x))))))))

(ert-deftest neoment-actions-report-preview-helper ()
  (should (equal (neoment-room--report-preview
                  (neoment-message--create :id "$i" :sender "@bob:s" :content "  hi  \nmore"))
                 "hi"))
  ;; Leading blank lines are skipped.
  (should (equal (neoment-room--report-preview
                  (neoment-message--create :id "$i" :sender "@bob:s" :content "\n  \nhello\nmore"))
                 "hello"))
  ;; A formatted body that starts with a list, whose markdown starts
  ;; with a newline.
  (should (equal (neoment-room--report-preview
                  (neoment-message--create :id "$i" :sender "@bob:s" :content "buy pills"
                                           :formatted-content "<ul><li>buy pills</li></ul>"))
                 "- buy pills"))
  ;; An attachment without a caption shows its label.
  (should (equal (neoment-room--report-preview
                  (neoment-message--create :id "$i" :sender "@bob:s" :content ""
                                           :attachment '(:type image :filename "cat.png")))
                 "cat.png"))
  ;; Neither a body nor an attachment.
  (should-not (neoment-room--report-preview
               (neoment-message--create :id "$i" :sender "@bob:s" :content "")))
  ;; A redacted message has no preview.
  (should-not (neoment-room--report-preview
               (neoment-message--create :id "$i" :sender "@bob:s"
                                        :content "Message deleted" :was-redacted t))))

(ert-deftest neoment-actions-report-redacted-message ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok nil)))
    (neoment-actions-test-msg "$x" "@bob:s" "Message deleted" 0 :was-redacted t)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "Message deleted")
    (neoment-actions-test-reporting '(:yn t :string "")
      (neoment-room-report)
      (should (equal asked '("Report the message from Bob (@bob:s) to your homeserver admins? "))))
    (should (string-suffix-p "/report/%24x" (plist-get (car neoment-test--requests) :url)))))

(ert-deftest neoment-actions-report-in-thread-buffer ()
  (neoment-actions-test
    (neoment-actions-test-msg "$root" "@alice:s" "root" 0 :thread-replies-count 1)
    (neoment-actions-test-msg "$t1" "@bob:s" "in thread" 1 :thread-root-id "$root")
    (neoment-actions-test-render)
    (neoment-actions-test-goto "root")
    (let ((thread (progn (neoment-room-open-thread) (current-buffer))))
      (unwind-protect
          (progn
            (neoment-actions-test-render)
            (neoment-actions-test-goto "in thread")
            (setq neoment-test--requests nil
                  neoment-actions-test--http (lambda (_) '(:ok nil)))
            (neoment-actions-test-reporting '(:yn t :string "")
              (call-interactively (keymap-lookup neoment-room-mode-map "!"))
              (should (equal asked '("Report the message \"in thread\" from Bob (@bob:s) to your homeserver admins? "))))
            (should (string-suffix-p "/rooms/%21r%3As/report/%24t1"
                                     (plist-get (car (last neoment-test--requests)) :url))))
        (kill-buffer thread)))))

(ert-deftest neoment-actions-report-sender-at-point ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok nil)))
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (neoment-actions-test-reporting '(:yn t :string "abuse")
      (neoment-room-report-user)
      (should (equal asked '("Report Alice (@alice:s) to your homeserver admins? ")))
      (should (equal read '("Reason for reporting Alice (@alice:s): "))))
    (let ((req (car neoment-test--requests)))
      (should (string-suffix-p "/users/%40alice%3As/report" (plist-get req :url)))
      (should (equal (plist-get req :json) '((reason . "abuse")))))))

(ert-deftest neoment-actions-report-user-prefix-reads-member ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (puthash "@bob:s" t (neoment-room-members room))
    (neoment-actions-test-goto "hello")
    (neoment-actions-test-reporting '(:yn nil :choice "@bob:s")
      (let ((current-prefix-arg '(4)))
        (call-interactively #'neoment-room-report-user))
      (should (equal read '("Report member: ")))
      (should (equal asked '("Report Bob (@bob:s) to your homeserver admins? "))))
    ;; Off a message, a member is read too.
    (goto-char (point-min))
    (neoment-actions-test-reporting '(:yn nil :choice "@bob:s")
      (call-interactively #'neoment-room-report-user)
      (should (equal read '("Report member: "))))))

(defmacro neoment-actions-test-ignoring (answers &rest body)
  "Run BODY answering `yes-or-no-p' with :yes and `completing-read' with :choice.
ANSWERS is a plist.  The questions asked are bound to `asked' and the
prompts read to `read', newest first.  No ignore change is in flight."
  (declare (indent 1))
  `(let ((asked nil) (read nil) (answers ,answers)
         (neoment-moderation--ignore-in-flight nil))
     (cl-letf (((symbol-function 'yes-or-no-p)
                (lambda (q) (push q asked) (plist-get answers :yes)))
               ((symbol-function 'completing-read)
                (lambda (prompt &rest _) (push prompt read) (plist-get answers :choice))))
       ,@body)))

(ert-deftest neoment-actions-ignore-sender-at-point ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok nil)))
    (neoment-client-set-ignored-users nil)
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (neoment-actions-test-ignoring '(:yes t)
      (call-interactively (keymap-lookup neoment-room-mode-map "h"))
      (should (equal asked '("Ignore Alice (@alice:s)? Their messages and invites will be hidden in every room. ")))
      (should-not read))
    (let ((req (car neoment-test--requests)))
      (should (eq (plist-get req :method) 'put))
      (should (string-suffix-p "/user/%40me%3As/account_data/m.ignored_user_list"
                               (plist-get req :url))))
    (should (neoment-user-ignored-p "@alice:s"))))

(ert-deftest neoment-actions-ignore-own-message-refused ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "mine")
    (neoment-actions-test-ignoring '(:yes t)
      (call-interactively #'neoment-room-ignore-user)
      (should-not asked))
    (should (neoment-test-message-p "You cannot ignore yourself"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-ignore-prefix-reads-user ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (neoment-actions-test-ignoring '(:yes nil :choice "@bob:s")
      (let ((current-prefix-arg '(4)))
        (call-interactively #'neoment-room-ignore-user))
      (should (equal read '("Ignore user: ")))
      (should (equal asked '("Ignore Bob (@bob:s)? Their messages and invites will be hidden in every room. "))))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-ignore-menu-keys ()
  (should (eq (neoment-actions-test-menu-command "h") 'neoment-room-ignore-user))
  (should (eq (neoment-actions-test-menu-command "Y") 'neoment-unignore-user))
  (should-not (keymap-lookup neoment-room-mode-map "Y"))
  (dolist (key '("h" "Y"))
    (should-not (memq :inapt-if-not
                      (flatten-tree (transient-get-suffix 'neoment-room-menu key)))))
  (require 'neoment)
  (should (eq (cadr (memq :command (flatten-tree (transient-get-suffix 'neoment-menu "i"))))
              'neoment-unignore-user))
  (should (eq (cadr (memq :command (flatten-tree (transient-get-suffix 'neoment-menu "I"))))
              'neoment-ignore-user))
  (should (eq (cdr (assoc "ignore" neoment-subcommands)) 'neoment-ignore-user))
  (should (eq (cdr (assoc "unignore" neoment-subcommands)) 'neoment-unignore-user)))

(ert-deftest neoment-actions-goto-replied-ignored-sender ()
  ;; The replied message of an ignored user is hidden: no history is
  ;; loaded and no question is asked.
  (neoment-actions-test
    (neoment-actions-test-msg "$b" "@bob:s" "reply" 5
                              :replying-to (neoment-message--create :id "$old" :sender "@alice:s"
                                                                    :content "old"))
    (neoment-actions-test-render)
    (neoment-client-set-ignored-users '("@alice:s"))
    (let ((questions nil))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q questions) t)))
        (neoment-actions-test-goto "reply")
        (neoment-room-goto-replied))
      (should-not questions))
    (should (neoment-test-message-p "The replied message is from an ignored user"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-list-pinned-ignored-sender-label ()
  (neoment-actions-test
    (neoment-actions-test-msg "$a" "@alice:s" "secret text" 0)
    (neoment-actions-test-msg "$b" "@bob:s" "visible" 0)
    (neoment-actions-test-render)
    (neoment-client-set-ignored-users '("@alice:s"))
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a" "$b")))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      (should (equal candidates '("2026-11-23 09:00  Bob: visible"
                                  "2026-11-23 09:00  Message from an ignored user")))
      (should-not (seq-find (lambda (c) (or (string-search "secret" c)
                                            (string-search "Alice" c)))
                            candidates)))))

(ert-deftest neoment-actions-report-room-from-menu ()
  (neoment-actions-test
    (neoment-actions-test-reporting '(:yn nil)
      (call-interactively (neoment-actions-test-report-menu-command "r"))
      (should (equal asked '("Report dev to your homeserver admins? "))))
    (should-not neoment-test--requests)))

;;;; Moderation keys and menu

(ert-deftest neoment-room-menu-moderation-keys ()
  (should (eq (neoment-actions-test-menu-command "X") 'neoment-room-unban))
  (should (eq (neoment-actions-test-menu-command "E") 'neoment-room-set-name))
  (should (eq (neoment-actions-test-menu-command "T") 'neoment-room-set-topic))
  (should (eq (neoment-actions-test-menu-command "c") 'neoment-room-set-avatar))
  (should (eq (neoment-actions-test-menu-command "C")
              'neoment-room-set-avatar-from-clipboard))
  (should (eq (neoment-actions-test-menu-command "D") 'neoment-room-remove-avatar))
  (should (eq (neoment-actions-test-menu-command "J") 'neoment-room-set-join-rule))
  (should (eq (neoment-actions-test-menu-command "H")
              'neoment-room-set-history-visibility))
  (should (eq (neoment-actions-test-menu-command "G")
              'neoment-room-toggle-guest-access))
  (should (eq (neoment-actions-test-menu-command "=")
              'neoment-room-set-required-level))
  (should (eq (neoment-actions-test-menu-command "S")
              'neoment-room-send-sticker))
  (should (eq (neoment-actions-test-menu-command "%")
              'neoment-room-toggle-read-only))
  (should (eq (neoment-actions-test-menu-command "!") 'neoment-room-report))
  (should (eq (neoment-actions-test-menu-command "&") 'neoment-room-report-menu))
  (dolist (key '("=" "%"))
    (should (memq 'neoment-room--may-set-required-level-p
                  (flatten-tree (transient-get-suffix 'neoment-room-menu key)))))
  ;; Reporting needs no power level.
  (dolist (key '("!" "&"))
    (should-not (memq :inapt-if-not
                      (flatten-tree (transient-get-suffix 'neoment-room-menu key))))))

(defun neoment-actions-test-report-menu-command (key)
  "Return the command of the `neoment-room-report-menu' suffix on KEY."
  (cadr (memq :command
              (flatten-tree (transient-get-suffix 'neoment-room-report-menu key)))))

(ert-deftest neoment-room-report-menu-keys ()
  (should (eq (neoment-actions-test-report-menu-command "m") 'neoment-room-report))
  (should (eq (neoment-actions-test-report-menu-command "r") 'neoment-room-report-room))
  (should (eq (neoment-actions-test-report-menu-command "u") 'neoment-room-report-user))
  (dolist (key '("m" "r" "u"))
    (should-not (memq :inapt-if-not
                      (flatten-tree (transient-get-suffix
                                     'neoment-room-report-menu key))))))

(defun neoment-actions-test-address-menu-command (key)
  "Return the command of the `neoment-room-address-menu' suffix on KEY."
  (cadr (memq :command
              (flatten-tree (transient-get-suffix 'neoment-room-address-menu key)))))

(ert-deftest neoment-room-menu-addresses-key ()
  (should (eq (neoment-actions-test-menu-command "#") 'neoment-room-address-menu))
  (should (eq (neoment-actions-test-address-menu-command "a") 'neoment-room-add-address))
  (should (eq (neoment-actions-test-address-menu-command "D")
              'neoment-room-remove-address))
  (should (eq (neoment-actions-test-address-menu-command "m")
              'neoment-room-set-main-address))
  (should (eq (neoment-actions-test-address-menu-command "p")
              'neoment-room-set-alt-addresses))
  (should (eq (neoment-actions-test-address-menu-command "v")
              'neoment-room-toggle-directory)))

(defun neoment-actions-test-my-profile-menu-command (key)
  "Return the command of the `neoment-room-my-profile-menu' suffix on KEY."
  (cadr (memq :command
              (flatten-tree (transient-get-suffix 'neoment-room-my-profile-menu key)))))

(ert-deftest neoment-room-menu-my-profile-key ()
  (require 'neoment-profile)
  (should (eq (neoment-actions-test-menu-command "@") 'neoment-room-my-profile-menu))
  (should (eq (neoment-actions-test-my-profile-menu-command "n")
              'neoment-set-room-display-name))
  (should (eq (neoment-actions-test-my-profile-menu-command "a")
              'neoment-set-room-avatar))
  (should (eq (neoment-actions-test-my-profile-menu-command "A")
              'neoment-reset-room-avatar))
  ;; Never inapt.
  (should-not (memq :inapt-if-not
                    (flatten-tree (transient-get-suffix 'neoment-room-menu "@"))))
  (dolist (key '("n" "a" "A"))
    (should-not (memq :inapt-if-not
                      (flatten-tree (transient-get-suffix
                                     'neoment-room-my-profile-menu key))))))

(ert-deftest neoment-actions-my-profile-from-menu ()
  (require 'neoment-profile)
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) 'pending))
    ;; M @ n reads the name in the room.
    (let (prompts)
      (cl-letf (((symbol-function 'read-string)
                 (lambda (p &optional initial &rest _) (push (list p initial) prompts) "Me")))
        (call-interactively (neoment-actions-test-my-profile-menu-command "n")))
      (should (equal prompts '(("Display name in dev: " "Me")))))
    ;; M @ A asks the reset question.
    (let (asked)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q asked) nil)))
        (call-interactively (neoment-actions-test-my-profile-menu-command "A")))
      (should (equal asked '("Use your profile avatar in dev? "))))))

(ert-deftest neoment-room-address-menu-inapt-entries ()
  (progn
    (dolist (key '("m" "p"))
      (should (memq 'neoment-room--may-set-addresses-p
                    (flatten-tree (transient-get-suffix 'neoment-room-address-menu key)))))
    (dolist (key '("a" "D" "v"))
      (should-not (memq :inapt-if-not
                        (flatten-tree (transient-get-suffix
                                       'neoment-room-address-menu key)))))))

(ert-deftest neoment-actions-kick-sender-at-point ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "hello")
    (let (asked)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q asked) nil))
                ((symbol-function 'completing-read)
                 (lambda (&rest _) (error "No completion expected"))))
        (call-interactively #'neoment-room-kick))
      (should (equal asked '("Kick Alice (@alice:s) from dev? "))))))

(ert-deftest neoment-actions-ban-without-message-reads-member ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (puthash "@bob:s" t (neoment-room-members room))
    (goto-char (point-min))
    (should-not (neoment-room-message-at-point t))
    (let (asked read)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q asked) nil))
                ((symbol-function 'completing-read)
                 (lambda (prompt collection &rest _)
                   (push (cons prompt (all-completions "" collection)) read)
                   "@bob:s")))
        (call-interactively #'neoment-room-ban))
      (should (equal read '(("Ban member: " "@bob:s"))))
      (should (equal asked '("Ban Bob (@bob:s) from dev? "))))))

(ert-deftest neoment-actions-kick-prefix-reads-member ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (puthash "@bob:s" t (neoment-room-members room))
    (neoment-actions-test-goto "hello")
    (let (asked)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q asked) nil))
                ((symbol-function 'completing-read) (lambda (&rest _) "@bob:s")))
        (let ((current-prefix-arg '(4)))
          (call-interactively #'neoment-room-kick)))
      (should (equal asked '("Kick Bob (@bob:s) from dev? "))))))

(ert-deftest neoment-actions-set-power-level-includes-self ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (goto-char (point-min))
    (setq neoment-actions-test--http (lambda (_) 'pending))
    (let (candidates)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt collection &rest _)
                   (setq candidates (all-completions "" collection))
                   "@me:s")))
        (call-interactively #'neoment-room-set-power-level))
      (should (member "@me:s" candidates))
      (should (string-search "m.room.power_levels"
                             (plist-get (car (last neoment-test--requests)) :url))))))

(ert-deftest neoment-actions-set-avatar-reads-file ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (let (prompt)
      (cl-letf (((symbol-function 'read-file-name)
                 (lambda (p &optional _dir _default mustmatch &rest _)
                   (setq prompt (list p mustmatch))
                   "/nonexistent/x.png")))
        (call-interactively (neoment-actions-test-menu-command "c")))
      (should (equal prompt '("Avatar image: " t))))))

(ert-deftest neoment-actions-regular-member-menu ()
  (neoment-actions-test
    (setf (neoment-room-power-levels room) (neoment-power-levels-from-content nil))
    (should (neoment-room--may-invite-p))
    (should-not (neoment-room--may-kick-p))
    (should-not (neoment-room--may-ban-p))
    (should-not (neoment-room--may-unban-p))
    (should-not (neoment-room--may-set-level-p))
    (should-not (neoment-room--may-set-name-p))
    (should-not (neoment-room--may-set-topic-p))
    (should-not (neoment-room--may-set-avatar-p))
    (should-not (neoment-room--may-set-join-rule-p))
    (should-not (neoment-room--may-set-history-visibility-p))
    (should-not (neoment-room--may-set-guest-access-p))
    (should-not (neoment-room--may-set-required-level-p))
    ;; Addresses menu: `m' and `p' are inapt.
    (should-not (neoment-room--may-set-addresses-p))
    ;; Unknown power levels allow every entry.
    (setf (neoment-room-power-levels room) nil)
    (should (neoment-room--may-kick-p))
    (should (neoment-room--may-set-topic-p))
    (should (neoment-room--may-set-avatar-p))
    (should (neoment-room--may-set-join-rule-p))
    (should (neoment-room--may-set-history-visibility-p))
    (should (neoment-room--may-set-guest-access-p))
    (should (neoment-room--may-set-required-level-p))
    (should (neoment-room--may-set-addresses-p))))

(ert-deftest neoment-actions-add-address-from-menu ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) 'pending))
    (let (prompts)
      (cl-letf (((symbol-function 'read-string)
                 (lambda (p &rest _) (push p prompts) "dev")))
        (call-interactively (neoment-actions-test-address-menu-command "a")))
      (should (equal prompts '("New address: #")))
      (should (string-search "/directory/room/%23dev%3As"
                             (plist-get (car (last neoment-test--requests)) :url))))))

(ert-deftest neoment-actions-toggle-directory-from-menu ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) '(:ok ((visibility . "private")))))
    (let (asked)
      (cl-letf (((symbol-function 'neoment--defer) (lambda (fn &rest args) (apply fn args)))
                ((symbol-function 'y-or-n-p) (lambda (q) (push q asked) nil)))
        (call-interactively (neoment-actions-test-address-menu-command "v")))
      (should (equal asked '("Publish dev in the room directory of s? "))))))

(ert-deftest neoment-actions-change-join-rule-from-menu ()
  (neoment-actions-test
    (setf (neoment-room-room-version room) "10")
    (setq neoment-actions-test--http (lambda (_) '(:ok ((join_rule . "invite")))))
    (let (read)
      (cl-letf (((symbol-function 'neoment--defer) (lambda (fn &rest args) (apply fn args)))
                ((symbol-function 'completing-read)
                 (lambda (prompt &rest _) (push prompt read) nil)))
        (call-interactively (neoment-actions-test-menu-command "J")))
      (should (equal read '("Who can join dev: "))))))

(ert-deftest neoment-actions-set-history-visibility-from-room ()
  (neoment-actions-test
    (setf (neoment-room-history-visibility room) "shared")
    (let (prompt)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (p _collection &optional _pred _require-match
                            _initial _hist def &rest _)
                   (setq prompt p)
                   def)))
        (call-interactively #'neoment-room-set-history-visibility))
      (should (equal prompt "Earlier messages keep their visibility. Who can \
read messages sent from now on? (default Members, all history): ")))
    ;; Accepting the default, the current value, sends nothing.
    (should-not neoment-test--requests)
    (should (neoment-test-message-p
             "History visibility unchanged: Members, all history"))))

(ert-deftest neoment-actions-set-guest-access-from-menu ()
  (neoment-actions-test
    (setf (neoment-room-guest-access room) "forbidden")
    (let (prompt)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (p _collection &optional _pred _require-match
                            _initial _hist def &rest _)
                   (setq prompt p)
                   def)))
        (call-interactively (neoment-actions-test-menu-command "G")))
      (should (equal prompt "Guests can join without an invite only while the room is public. \
Guest access (default Forbidden): ")))
    ;; Accepting the default, the current value, sends nothing.
    (should-not neoment-test--requests)
    (should (neoment-test-message-p "Guest access unchanged: Forbidden"))))

(ert-deftest neoment-actions-change-permission-from-menu ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) 'pending))
    (let (read)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt &rest _) (push prompt read) "Kick users")))
        (call-interactively (neoment-actions-test-menu-command "=")))
      (should (equal read '("Change permission: ")))
      (should (string-search "/rooms/%21r%3As/state/m.room.power_levels"
                             (plist-get (car (last neoment-test--requests)) :url))))))

(ert-deftest neoment-actions-toggle-read-only-from-menu ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (lambda (req)
            (if (eq (plist-get req :method) 'get)
                '(:ok ((users . ((@me:s . 100)))))
              '(:ok ((event_id . "$e"))))))
    (cl-letf (((symbol-function 'neoment--defer) (lambda (fn &rest args) (apply fn args))))
      (call-interactively (neoment-actions-test-menu-command "%")))
    (let ((put (car (last neoment-test--requests))))
      (should (eq (plist-get put :method) 'put))
      (should (string-search "/rooms/%21r%3As/state/m.room.power_levels"
                             (plist-get put :url)))
      (should (equal (alist-get 'events_default (plist-get put :json)) 50)))
    (should (neoment-test-message-p
             "dev is now read-only: only moderators can send messages"))))

(ert-deftest neoment-actions-redact-other-without-level ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setf (neoment-room-power-levels room) (neoment-power-levels-from-content nil))
    (neoment-actions-test-goto "hello")
    (cl-letf (((symbol-function 'read-string)
               (lambda (&rest _) (error "No reason expected"))))
      (neoment-room-redact))
    (should (neoment-test-message-p
             "You need power level 50 to redact other people's messages"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-redact-own-without-redact-level ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setf (neoment-room-power-levels room) (neoment-power-levels-from-content nil))
    (neoment-actions-test-goto "mine")
    (let (asked)
      (cl-letf (((symbol-function 'read-string) (lambda (p &rest _) (push p asked) "")))
        (neoment-room-redact))
      (should asked))
    (should (string-search "/redact/" (plist-get (car neoment-test--requests) :url)))))

;;;; Send permission

(defun neoment-actions-test-read-only (&optional events)
  "Make room !r:s refuse messages to the user, with EVENTS levels."
  (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
        (list :users '(("@me:s" . 0)) :users-default nil
              :events events :events-default 50)))

(defconst neoment-actions-test-no-post
  "You do not have permission to post to this room")

(ert-deftest neoment-actions-compose-refused-in-read-only-room ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only)
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (push args opened))))
        (neoment-room-compose)
        (should (neoment-test-message-p neoment-actions-test-no-post))
        (neoment-actions-test-goto "hello")
        (setq neoment-test--messages nil)
        (neoment-room-reply)
        (should (neoment-test-message-p neoment-actions-test-no-post))
        (neoment-actions-test-goto "mine")
        (setq neoment-test--messages nil)
        (neoment-room-edit)
        (should (neoment-test-message-p neoment-actions-test-no-post))
        ;; t on a message with no thread would start one.
        (setq neoment-test--messages nil)
        (neoment-room-open-thread)
        (should (neoment-test-message-p neoment-actions-test-no-post)))
      (should-not opened)
      (should (eq (neoment-test-message-level
                   (concat "[Neoment] " neoment-actions-test-no-post))
                  'error)))))

(ert-deftest neoment-actions-compose-really-opens-no-buffer-in-read-only-room ()
  (neoment-actions-test
    (neoment-actions-test-read-only)
    (let ((before (buffer-list)))
      (neoment-room-compose)
      (should-not (seq-find (lambda (b) (string-prefix-p "*neoment-compose" (buffer-name b)))
                            (buffer-list)))
      (should (equal (length before) (length (buffer-list)))))))

(ert-deftest neoment-actions-read-thread-in-read-only-room ()
  (neoment-actions-test
    (neoment-actions-test-read-only)
    (neoment-actions-test-msg "$root" "@alice:s" "root" 0 :thread-replies-count 1)
    (neoment-actions-test-msg "$t1" "@bob:s" "in thread" 1 :thread-root-id "$root")
    (neoment-actions-test-render)
    (neoment-actions-test-goto "root")
    (let ((thread (progn (neoment-room-open-thread) (current-buffer))))
      (unwind-protect
          (progn
            (should (equal neoment--thread-root-id "$root"))
            (should-not (neoment-test-message-p neoment-actions-test-no-post))
            (neoment-actions-test-render)
            (should (string-search neoment-actions-test-no-post (buffer-string))))
        (kill-buffer thread)))))

(ert-deftest neoment-actions-compose-opens-in-allowed-room ()
  (neoment-actions-test
    (setf (neoment-room-power-levels room)
          '(:users (("@me:s" . 50)) :users-default nil :events nil :events-default 50))
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (push args opened))))
        (neoment-room-compose))
      (should (equal opened '(("!r:s" :thread-root-id nil))))
      (should-not neoment-test--messages))))

(ert-deftest neoment-actions-react-refused-without-permission ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only)
    (neoment-actions-test-goto "line1")
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "👍")))
      (neoment-room-react-text))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p "You do not have permission to react in this room"))))

(ert-deftest neoment-actions-react-allowed-by-event-level ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only '(("m.reaction" . 0)))
    (neoment-actions-test-goto "line1")
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "👍")))
      (neoment-room-react-text))
    (should (string-match-p "/send/m.reaction/"
                            (plist-get (car neoment-test--requests) :url)))))

(ert-deftest neoment-actions-remove-own-reaction-without-permission ()
  ;; No `m.reaction' permission, but redactions are allowed.
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only '(("m.room.redaction" . 0)))
    (neoment-actions-test-goto "hello")
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "👍")))
      (neoment-room-react-text))
    (let ((req (car neoment-test--requests)))
      (should (string-match-p "/redact/%24re/neoment-el-" (plist-get req :url))))
    (should-not (neoment-test-message-p "You do not have permission to react in this room"))))

(ert-deftest neoment-actions-compose-in-thread-buffer-refused-in-read-only-room ()
  (neoment-actions-test
    (neoment-actions-test-read-only)
    (neoment-actions-test-msg "$root" "@alice:s" "root" 0 :thread-replies-count 1)
    (setq neoment--thread-root-id "$root")
    (neoment-actions-test-render)
    (let (opened)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (push args opened))))
        (call-interactively (keymap-lookup neoment-room-mode-map "RET")))
      (should-not opened)
      (should (neoment-test-message-p neoment-actions-test-no-post)))))

(ert-deftest neoment-actions-react-emoji-refused-before-prompting ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only)
    (neoment-actions-test-goto "line1")
    (let ((prompted nil))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (&rest _) (setq prompted t) nil))
                ((symbol-function 'read-string)
                 (lambda (&rest _) (setq prompted t) "")))
        (neoment-room-react-emoji)
        (neoment-room-react-text))
      (should-not prompted)
      (should-not neoment-test--requests)
      (should (neoment-test-message-p "You do not have permission to react in this room")))))

(ert-deftest neoment-actions-react-prompts-with-own-reaction-in-read-only-room ()
  ;; The user may want to remove the own reaction, so `A' still asks.
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only)
    (neoment-actions-test-goto "hello")
    (let ((prompted nil))
      (cl-letf (((symbol-function 'read-string)
                 (lambda (&rest _) (setq prompted t) "")))
        (neoment-room-react-text))
      (should prompted)
      (should-not (neoment-test-message-p
                   "You do not have permission to react in this room")))))

(ert-deftest neoment-actions-remove-own-reaction-without-redaction-permission ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-read-only '(("m.reaction" . 0) ("m.room.redaction" . 50)))
    (neoment-actions-test-goto "hello")
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "👍")))
      (neoment-room-react-text))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p
             "You do not have permission to remove reactions in this room"))))

(ert-deftest neoment-actions-toggle-reaction-at-point-without-permission ()
  "RET on a reaction bubble respects the reaction and redaction levels."
  (neoment-actions-test
    (neoment-actions-test-msg "$a" "@alice:s" "hello" 0
                              :reactions '(("👍" ("$re" . "@me:s"))
                                           ("mxc://s/a" ("$rc" . "@bob:s")))
                              :reaction-shortcodes '(("mxc://s/a" . ":party:")))
    (neoment-actions-test-read-only)
    (neoment-actions-test-render)
    ;; Joining someone else's custom reaction needs `m.reaction'.
    (goto-char (point-min))
    (search-forward ":party:")
    (backward-char 2)
    (should-not (neoment-actions-test-press-ret))
    (should (neoment-test-message-p "You do not have permission to react in this room"))
    ;; Removing the own reaction needs `m.room.redaction'.
    (setq neoment-test--messages nil)
    (goto-char (point-min))
    (search-forward "👍")
    (backward-char 1)
    (should-not (neoment-actions-test-press-ret))
    (should (neoment-test-message-p
             "You do not have permission to remove reactions in this room"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-forward-skips-read-only-rooms ()
  (neoment-actions-test
    (dolist (spec '(("!dev:s" . "dev2") ("!ann:s" . "announcements")))
      (let ((r (neoment-get-room (car spec))))
        (setf (neoment-room-name r) (cdr spec))
        (puthash "@me:s" t (neoment-room-members r))))
    (setf (neoment-room-power-levels (neoment-get-room "!ann:s"))
          '(:users nil :users-default nil :events nil :events-default 50))
    (neoment-actions-test-msg "$a" "@alice:s" "hello" 0)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "hello")
    (let (offered)
      (cl-letf (((symbol-function 'neoment-rooms-pick)
                 (lambda (ids &rest _) (setq offered ids))))
        (neoment-room-forward))
      (should (member "!dev:s" offered))
      (should (member "!r:s" offered))
      (should-not (member "!ann:s" offered)))))

;;;; Reply quote

(defun neoment-actions-test-long-quote ()
  "Add two replies to a message of twelve lines and render.
The first, `I agree', has a reaction, a thread and a receipt."
  (let ((quoted (neoment-message--create
                 :id "$q" :sender "@alice:s"
                 :content (mapconcat (lambda (i) (format "line%d" i))
                                     (number-sequence 1 12) "\n"))))
    (neoment-actions-test-msg "$b" "@bob:s" "I agree\nfully" 1 :replying-to quoted
                              :reactions '(("👍" ("$re" . "@me:s")))
                              :thread-replies-count 2)
    (neoment-actions-test-msg "$c" "@me:s" "me too" 2 :replying-to quoted)
    (neoment-actions-test-receipt "@alice:s" "$b" 1000)
    (neoment-actions-test-render)))

(defun neoment-actions-test-count (text)
  "Return how many times TEXT is in the buffer."
  (how-many (regexp-quote text) (point-min) (point-max)))

(defun neoment-actions-test-on (text)
  "Move to the start of TEXT in the buffer."
  (goto-char (point-min))
  (search-forward text)
  (goto-char (match-beginning 0)))

(ert-deftest neoment-actions-toggle-quote-from-any-line ()
  (neoment-actions-test
    (neoment-actions-test-long-quote)
    (dolist (text '("┃ Alice:" "┃ line2" "I agree" "fully" "👍" "2 replies" "Read by"))
      (ert-info (text)
        (neoment-actions-test-on text)
        (neoment-room-toggle-reply-quote)
        ;; Only this message changes.
        (should (= (neoment-actions-test-count "┃ line12") 1))
        (should (= (neoment-actions-test-count "┃ line3…") 1))
        (should (equal neoment-room--expanded-quotes '("$b")))
        (neoment-room-toggle-reply-quote)
        (should (= (neoment-actions-test-count "┃ line12") 0))
        (should (= (neoment-actions-test-count "┃ line3…") 2))
        (should-not neoment-room--expanded-quotes)))
    ;; From the menu
    (neoment-actions-test-on "me too")
    (call-interactively (neoment-actions-test-menu-command "TAB"))
    (should (equal neoment-room--expanded-quotes '("$c")))))

(ert-deftest neoment-actions-toggle-quote-nothing-cut ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (neoment-actions-test-msg "$p" "@bob:s" "pending" 4
                              :replying-to (neoment-message--create :id "$x" :placeholder t))
    (neoment-actions-test-render)
    (pcase-dolist (`(,text . ,message)
                   '(("line2" . "The reply quote is already shown in full")
                     ("pending" . "The reply quote is already shown in full")
                     ("mine" . "This message is not replying to another message")
                     ("November" . "No message under the cursor")))
      (ert-info (text)
        (goto-char (point-min))
        (unless (equal text "November")
          (neoment-actions-test-on text))
        (setq neoment-test--messages nil)
        (let ((before (buffer-string)))
          (neoment-room-toggle-reply-quote)
          (should (neoment-test-message-p message))
          (should (equal (buffer-string) before)))))
    ;; No limit
    (neoment-actions-test-long-quote)
    (setq neoment-test--messages nil)
    (let ((neoment-reply-quote-max-lines nil))
      (neoment-actions-test-render)
      (neoment-actions-test-on "I agree")
      (neoment-room-toggle-reply-quote)
      (should (neoment-test-message-p "The reply quote is already shown in full")))
    (should-not neoment-room--expanded-quotes)))

(ert-deftest neoment-actions-toggle-quote-keeps-point ()
  (neoment-actions-test
    (neoment-actions-test-long-quote)
    ;; Text after the quote, the header line and a line always shown.
    (dolist (text '("agree" "fully" "2 replies" "Read by" "Alice:" "ine2"))
      (ert-info (text)
        (neoment-actions-test-on text)
        (dotimes (_ 2)
          (neoment-room-toggle-reply-quote)
          (should (looking-at-p (regexp-quote text)))
          (should (equal (get-text-property (point) 'neoment-message) "$b")))))
    ;; The end of the buffer
    (goto-char (point-max))
    (dotimes (_ 2)
      (neoment-room-toggle-reply-quote)
      (should (eobp)))
    ;; Text that gets hidden
    (dolist (text '("ine4" "ine10" "ine12"))
      (ert-info (text)
        (neoment-actions-test-on "agree")
        (neoment-room-toggle-reply-quote)
        (neoment-actions-test-on text)
        (neoment-room-toggle-reply-quote)
        (should (equal (neoment-test-display-current-line) "┃ line3…"))
        (should (equal (get-text-property (point) 'neoment-message) "$b"))))))

;; A toggle also draws changes of the model that were waiting for the
;; idle render.
(ert-deftest neoment-actions-toggle-quote-keeps-point-with-pending-changes ()
  (dolist (expanded '(nil t))
    (dolist (change '(add remove quoted previous edit))
      (ert-info ((format "%s, expanded: %s" change expanded))
        (neoment-actions-test
          (neoment-actions-test-msg "$a" "@bob:s" "previous message" 0)
          (neoment-actions-test-long-quote)
          (let ((message (neoment-room-get-message room "$b"))
                (reactions '(("🎉" ("$rf" . "@me:s")) ("👍" ("$re" . "@me:s")))))
            (when (eq change 'add)
              (setf (neoment-message-reactions message) nil))
            (when expanded
              (setq neoment-room--expanded-quotes '("$b")))
            (neoment-actions-test-render)
            (neoment-actions-test-on "agree")
            (pcase change
              ('add (setf (neoment-message-reactions message) reactions))
              ('remove (setf (neoment-message-reactions message) nil
                             (neoment-message-thread-replies-count message) nil))
              ('quoted (setf (neoment-message-content
                              (neoment-message-replying-to message))
                             "1\n2\n3\n4"))
              ('edit
               (neoment-events-handle
                room (neoment-test-event
                      "m.room.message" :id "$e" :ts 1795999999000 :sender "@bob:s"
                      :content `((msgtype . "m.text") (body . "* I agree")
                                 (m.new_content . ((msgtype . "m.text") (body . "I agree")))
                                 (m.relates_to . ((rel_type . "m.replace")
                                                  (event_id . ,(copy-sequence "$b"))))))))
              ('previous (neoment-actions-test-msg "$a2" "@bob:s" "one\ntwo" 0.5)))
            (neoment-room-toggle-reply-quote)
            (should (looking-at-p "agree"))
            (should (equal (get-text-property (point) 'neoment-message) "$b"))
            ;; Text that is gone: stay in the message.
            (when (eq change 'add)
              (neoment-actions-test-on "🎉")
              (end-of-line)
              (setf (neoment-message-reactions message) nil
                    (neoment-message-thread-replies-count message) nil)
              (neoment-room-toggle-reply-quote)
              (should (equal (get-text-property (point) 'neoment-message) "$b")))))))))

;; The end of the buffer belongs to the last message, but has no text of it.
(ert-deftest neoment-actions-toggle-quote-at-end-with-pending-message ()
  (neoment-actions-test
    (neoment-actions-test-long-quote)
    (setq neoment-room--expanded-quotes '("$c"))
    (neoment-actions-test-render)
    (goto-char (point-max))
    (neoment-actions-test-msg "$d" "@bob:s" (string-join (make-list 20 "new") "\n") 3)
    (neoment-room-toggle-reply-quote)
    (should (equal (get-text-property (point) 'neoment-message) "$c"))
    (should (looking-back "me too" (line-beginning-position)))))

;;;; Pinned messages (issue #305)

(defun neoment-actions-test-pin-route (routes)
  "Return an HTTP handler answering by URL from ROUTES.
ROUTES is a list of (SUBSTRING . RESULT); other requests stay pending."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (or (cdr (seq-find (lambda (route) (string-search (car route) url)) routes))
          'pending))))

(defconst neoment-actions-test-pin-state "/state/m.room.pinned_events/"
  "URL part of the pin state of a room.")

(defmacro neoment-actions-test-pinned-list (&rest body)
  "Run BODY with `completing-read' answering `answer' and recording `candidates'.
`answer' is a function of the candidates returning the choice; by
default the first candidate.  `jumps' records the calls of
`neoment-room--goto-pinned' as (ID MESSAGE)."
  (declare (indent 0))
  `(let ((candidates nil)
         (answer #'car)
         (jumps nil))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (_prompt table &rest _)
                  (setq candidates (all-completions "" table))
                  (funcall answer candidates)))
               ((symbol-function 'neoment-room--goto-pinned)
                (lambda (_room-id id message) (push (list id message) jumps))))
       ,@body)))

(ert-deftest neoment-actions-list-pinned-order-and-labels ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a" "$old" "$gone" "$b"))))
             ("/event/%24old" . (:ok ((type . "m.room.message") (event_id . "$old")
                                      (sender . "@bob:s") (origin_server_ts . 1000)
                                      (content . ((msgtype . "m.text")
                                                  (body . "ancient\nmore"))))))
             ("/event/%24gone" . (:error (:status 404 :errcode "M_NOT_FOUND"))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      ;; Newest pin first.
      (should (equal candidates
                     '("2026-11-23 09:02  Bob: line1"
                       "[Unavailable message] $gone"
                       "1970-01-01 00:00  Bob: ancient"
                       "2026-11-23 09:00  Alice: hello")))
      (should (equal (caar jumps) "$b"))
      (should (equal (neoment-room-pinned-events room) '("$a" "$old" "$gone" "$b")))
      ;; The fetched event is not added to the room.
      (should-not (neoment-room-get-message room "$old"))
      ;; The chosen candidate jumps to its message.
      (setq answer (lambda (c) (nth 2 c)) jumps nil)
      (neoment-room-list-pinned)
      (should (equal (caar jumps) "$old"))
      (should (equal (neoment-message-content (cadar jumps)) "ancient\nmore"))
      (setq answer (lambda (c) (nth 1 c)) jumps nil)
      (neoment-room-list-pinned)
      (should (equal (car jumps) '("$gone" :unavailable))))))

(ert-deftest neoment-actions-list-pinned-label-collision ()
  (neoment-actions-test
    (neoment-actions-test-msg "$a" "@alice:s" "same" 0)
    (neoment-actions-test-msg "$b" "@alice:s" "same" 0)
    (neoment-actions-test-render)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a" "$b")))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      (should (equal candidates '("2026-11-23 09:00  Alice: same"
                                  "2026-11-23 09:00  Alice: same (2)"))))))

(ert-deftest neoment-actions-list-pinned-none-and-errors ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:error (:status 404 :errcode "M_NOT_FOUND"))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      (should (neoment-test-message-p "No pinned messages in this room"))
      (should-not candidates)
      (setq neoment-actions-test--http
            (neoment-actions-test-pin-route
             `((,neoment-actions-test-pin-state . (:error (:error "Timeout"))))))
      (neoment-room-list-pinned)
      (should (neoment-test-message-p "Failed to load the pinned messages: Timeout"))
      (should-not candidates)))
  ;; Not a joined room.
  (neoment-actions-test
    (setq neoment--room-id "!nope:s")
    (neoment-room-list-pinned)
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

;;;; Thread list (issue #319)

(defun neoment-actions-test-thread-root (id sender body &rest props)
  "Return a /threads entry: root ID by SENDER with BODY.
PROPS are :ts (the root's), :count and :latest-ts."
  (let ((thread `((count . ,(or (plist-get props :count) 1)))))
    (when (plist-get props :latest-ts)
      (push `(latest_event . ((type . "m.room.message") (event_id . ,(concat id "-latest"))
                              (sender . "@bob:s")
                              (origin_server_ts . ,(plist-get props :latest-ts))
                              (content . ((msgtype . "m.text") (body . "latest")))))
            thread))
    `((type . "m.room.message") (event_id . ,id) (sender . ,sender)
      (origin_server_ts . ,(or (plist-get props :ts) 1000))
      (content . ((msgtype . "m.text") (body . ,body)))
      (unsigned . ((m.relations . ((m.thread . ,thread))))))))

(defun neoment-actions-test-utc-ms (year month day hour minute)
  "Return the ms timestamp of YEAR-MONTH-DAY HOUR:MINUTE UTC."
  (* 1000 (truncate (float-time (encode-time (list 0 minute hour day month year nil nil 0))))))

(defmacro neoment-actions-test-thread-list (&rest body)
  "Run BODY with `completing-read' answering `answer' and recording `candidates'.
`answer' is a function of the candidates returning the choice; by
default the first candidate.  `prompts' records the prompts.  Thread
buffers opened by BODY are killed."
  (declare (indent 0))
  `(let ((candidates nil)
         (prompts nil)
         (answer #'car))
     (unwind-protect
         (save-window-excursion
           (cl-letf (((symbol-function 'completing-read)
                      (lambda (prompt table &rest _)
                        (push prompt prompts)
                        (setq candidates (all-completions "" table))
                        (funcall answer candidates))))
             ,@body))
       (dolist (b (buffer-list))
         (when (and (buffer-live-p b)
                    (buffer-local-value 'neoment--thread-root-id b))
           (kill-buffer b))))))

(defun neoment-actions-test-threads-query ()
  "Return the query of the latest /threads request."
  (plist-get (car (last (neoment-actions-test-requests-to "/threads"))) :query))

(ert-deftest neoment-actions-list-threads-labels-and-open ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `(("/threads"
              . (:ok ((chunk
                       . (,(neoment-actions-test-thread-root
                            "$plan" "@alice:s" "Release plan\nmore" :count 4
                            :ts (neoment-actions-test-utc-ms 2026 12 1 9 0)
                            :latest-ts (neoment-actions-test-utc-ms 2026 12 20 14 5))
                          ,(neoment-actions-test-thread-root
                            "$one" "@bob:s" "Lunch?" :count 1
                            :ts (neoment-actions-test-utc-ms 2026 12 19 12 0))
                          ,(neoment-actions-test-thread-root
                            "$same" "@bob:s" "Lunch?" :count 1
                            :ts (neoment-actions-test-utc-ms 2026 12 19 12 0))))))))))
    (neoment-actions-test-thread-list
      (neoment-room-list-threads)
      (let ((req (car (neoment-actions-test-requests-to "/threads"))))
        (should (equal (plist-get req :url)
                       "https://hs.example/_matrix/client/v1/rooms/%21r%3As/threads")))
      (should (equal (neoment-actions-test-threads-query) '((include . "all") (limit . "50"))))
      (should (equal prompts '("Thread: ")))
      ;; Server order, no "Load more threads..." without a next page.
      (should (equal candidates
                     '("2026-12-20 14:05  Alice: Release plan  (4 replies)"
                       "2026-12-19 12:00  Bob: Lunch?  (1 reply)"
                       "2026-12-19 12:00  Bob: Lunch?  (1 reply) (2)")))
      ;; The chosen thread opens with its root from the list.
      (let ((thread (neoment-room--find-buffer "!r:s" "$plan")))
        (should thread)
        (should (equal (buffer-name thread) "*neoment-thread: Alice in dev*")))
      (should-not (neoment-actions-test-requests-to "/event/"))
      (should (neoment-actions-test-requests-to "/relations/%24plan/m.thread"))
      (should (neoment-message-thread-only (neoment-room-get-message room "$plan")))
      ;; With a prefix argument, only the user's threads.
      (neoment-room-list-threads '(4))
      (should (equal (neoment-actions-test-threads-query)
                     '((include . "participated") (limit . "50")))))))

(ert-deftest neoment-actions-list-threads-ignored-sender ()
  (neoment-actions-test
    (neoment-client-set-ignored-users '("@alice:s"))
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `(("/threads"
              . (:ok ((chunk . (,(neoment-actions-test-thread-root
                                  "$a" "@alice:s" "secret text" :count 2
                                  :ts (neoment-actions-test-utc-ms 2026 12 19 12 0))))))))))
    (neoment-actions-test-thread-list
      (setq answer #'ignore)
      (neoment-room-list-threads)
      (should (equal candidates '("2026-12-19 12:00  Thread from an ignored user"))))))

(ert-deftest neoment-actions-list-threads-load-more ()
  (neoment-actions-test
    (setq neoment-actions-test--http
          (lambda (args)
            (if (not (string-search "/threads" (plist-get args :url)))
                'pending
              (if (assq 'from (plist-get args :query))
                  `(:ok ((chunk . (,(neoment-actions-test-thread-root "$b" "@bob:s" "second"
                                                                      :ts 1000)))))
                `(:ok ((chunk . (,(neoment-actions-test-thread-root "$a" "@alice:s" "first"
                                                                    :ts 2000)))
                       (next_batch . "n1")))))))
    (neoment-actions-test-thread-list
      (let ((asked nil))
        (setq answer (lambda (c) (push c asked) (car (last c))))
        (neoment-room-list-threads)
        (should (equal (neoment-actions-test-threads-query)
                       '((include . "all") (limit . "50") (from . "n1"))))
        (should (equal (nreverse asked)
                       '(("1970-01-01 00:00  Alice: first  (1 reply)"
                          "Load more threads...")
                         ("1970-01-01 00:00  Alice: first  (1 reply)"
                          "1970-01-01 00:00  Bob: second  (1 reply)"))))
        ;; The last entry of the last page was opened.
        (should (neoment-room--find-buffer "!r:s" "$b"))))))

(ert-deftest neoment-actions-list-threads-from-thread-buffer ()
  (neoment-actions-test
    (setq neoment--thread-root-id "$x")
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route '(("/threads" . (:ok ((chunk)))))))
    (neoment-actions-test-thread-list
      (neoment-room-list-threads)
      (should (string-suffix-p "/v1/rooms/%21r%3As/threads"
                               (plist-get (car (neoment-actions-test-requests-to "/threads"))
                                          :url)))
      ;; No threads: nothing is read.
      (should (neoment-test-message-p "No threads in this room"))
      (should-not prompts))))

(ert-deftest neoment-actions-list-threads-errors ()
  (neoment-actions-test
    (neoment-actions-test-thread-list
      (setq neoment-actions-test--http
            (neoment-actions-test-pin-route
             '(("/threads" . (:error (:status 400 :errcode "M_UNRECOGNIZED"))))))
      (neoment-room-list-threads)
      (should (neoment-test-message-p "This server does not support thread lists"))
      (setq neoment-actions-test--http
            (neoment-actions-test-pin-route '(("/threads" . (:error (:error "Timeout"))))))
      (neoment-room-list-threads)
      (should (neoment-test-message-p "Failed to load the threads: Timeout"))
      (should-not prompts)))
  ;; Not a joined room, such as a preview.
  (neoment-actions-test
    (setq neoment--room-id "!nope:s")
    (neoment-room-list-threads)
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-list-threads-menu-key ()
  (should (eq (neoment-actions-test-menu-command "M-t") 'neoment-room-list-threads)))

(defun neoment-actions-test-pin-sent ()
  "Return the JSON of the pin state sent, or nil."
  (let ((req (seq-find (lambda (r) (eq (plist-get r :method) 'put))
                       (neoment-actions-test-requests-to
                        neoment-actions-test-pin-state))))
    (and req (neoment-json-encode (plist-get req :json)))))

(defmacro neoment-actions-test-toggle (state text &rest body)
  "Run BODY after pressing `x' on TEXT with the server pin STATE result."
  (declare (indent 2))
  `(neoment-actions-test
     (neoment-actions-test-standard)
     (setq neoment-actions-test--http
           (lambda (args)
             (if (and (string-search neoment-actions-test-pin-state (plist-get args :url))
                      (not (eq (plist-get args :method) 'put)))
                 ,state
               '(:ok ((event_id . "$new"))))))
     (neoment-actions-test-goto ,text)
     (call-interactively (keymap-lookup neoment-room-mode-map "x"))
     ,@body))

(ert-deftest neoment-actions-toggle-pin ()
  (neoment-actions-test-toggle '(:ok ((pinned "$a"))) "line1"
    (should (equal (neoment-actions-test-pin-sent) "{\"pinned\":[\"$a\",\"$b\"]}"))
    (should (neoment-test-message-p "Message pinned")))
  (neoment-actions-test-toggle '(:ok ((pinned "$a" "$b"))) "hello"
    (should (equal (neoment-actions-test-pin-sent) "{\"pinned\":[\"$b\"]}"))
    (should (neoment-test-message-p "Message unpinned")))
  (neoment-actions-test-toggle '(:ok ((pinned "$a"))) "hello"
    (should (equal (neoment-actions-test-pin-sent) "{\"pinned\":[]}")))
  (neoment-actions-test-toggle '(:error (:status 404 :errcode "M_NOT_FOUND")) "hello"
    (should (equal (neoment-actions-test-pin-sent) "{\"pinned\":[\"$a\"]}")))
  (neoment-actions-test-toggle '(:error (:error "Timeout")) "hello"
    (should (neoment-test-message-p "Failed to load the pinned messages: Timeout"))
    (should-not (neoment-actions-test-pin-sent)))
  (neoment-actions-test-toggle '(:ok nil) "Carol joined"
    (should (neoment-test-message-p "Only messages can be pinned"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-toggle-pin-edited-message ()
  (neoment-actions-test
    (neoment-actions-test-msg "$orig" "@alice:s" "edited text" 0
                              :edit-data '(:id "$orig" :timestamp 2))
    (setf (neoment-message-id (neoment-room-get-message room "$orig")) "$edit")
    (neoment-actions-test-render)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (eq (plist-get args :method) 'put)
                '(:ok ((event_id . "$new")))
              '(:ok ((pinned))))))
    (neoment-actions-test-goto "edited text")
    (neoment-room-toggle-pin)
    (should (equal (neoment-actions-test-pin-sent) "{\"pinned\":[\"$orig\"]}"))))

(ert-deftest neoment-actions-toggle-pin-permission ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content
           '((users . ((@me:s . 0))) (events . ((m.room.pinned_events . 50))))))
    (neoment-actions-test-goto "hello")
    (neoment-room-toggle-pin)
    (should (neoment-test-message-p "You need power level 50 to pin messages in dev"))
    (should-not neoment-test--requests))
  ;; Unknown power levels: the server decides.
  (neoment-actions-test-toggle '(:ok ((pinned))) "hello"
    (should-not (neoment-room-power-levels room))
    (should (neoment-actions-test-pin-sent)))
  ;; Server refusals.
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (eq (plist-get args :method) 'put)
                '(:error (:status 403 :errcode "M_FORBIDDEN" :error "No way"))
              '(:ok ((pinned))))))
    (neoment-actions-test-goto "hello")
    (neoment-room-toggle-pin)
    (should (neoment-test-message-p "Not allowed to pin messages in dev: No way"))
    (setq neoment-actions-test--http
          (lambda (args)
            (if (eq (plist-get args :method) 'put)
                '(:error (:error "Timeout"))
              '(:ok ((pinned))))))
    (neoment-room-toggle-pin)
    (should (neoment-test-message-p "Failed to pin messages: Timeout"))))

(ert-deftest neoment-actions-toggle-pin-edit-id-pinned ()
  ;; The indicator shows for the edit's id too, so `x' unpins it.
  (dolist (case '((("$edit") . "{\"pinned\":[]}")
                  (("$orig" "$x" "$edit") . "{\"pinned\":[\"$x\"]}")
                  (("$x") . "{\"pinned\":[\"$x\",\"$orig\"]}")))
    (neoment-actions-test
      (neoment-actions-test-msg "$orig" "@alice:s" "edited text" 0
                                :edit-data '(:id "$orig" :timestamp 2))
      (setf (neoment-message-id (neoment-room-get-message room "$orig")) "$edit")
      (neoment-actions-test-render)
      (setq neoment-actions-test--http
            (lambda (args)
              (if (eq (plist-get args :method) 'put)
                  '(:ok ((event_id . "$new")))
                `(:ok ((pinned ,@(car case)))))))
      (neoment-actions-test-goto "edited text")
      (neoment-room-toggle-pin)
      (should (equal (neoment-actions-test-pin-sent) (cdr case)))
      (should (neoment-test-message-p
               (if (equal (car case) '("$x")) "Message pinned" "Message unpinned"))))))

(ert-deftest neoment-actions-toggle-pin-redacted-and-placeholder ()
  ;; A redacted message cannot be pinned...
  (neoment-actions-test
    (neoment-actions-test-msg "$d" "@alice:s" "gone" 0 :was-redacted t)
    (neoment-actions-test-render)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (eq (plist-get args :method) 'put)
                '(:ok ((event_id . "$new")))
              '(:ok ((pinned "$x"))))))
    (neoment-actions-test-goto "gone")
    (neoment-room-toggle-pin)
    (should (neoment-test-message-p "Redacted messages cannot be pinned"))
    (should-not (neoment-actions-test-pin-sent))
    ;; ...but a pinned one can be unpinned.
    (setq neoment-actions-test--http
          (lambda (args)
            (if (eq (plist-get args :method) 'put)
                '(:ok ((event_id . "$new")))
              '(:ok ((pinned "$x" "$d"))))))
    (neoment-room-toggle-pin)
    (should (equal (neoment-actions-test-pin-sent) "{\"pinned\":[\"$x\"]}"))
    (should (neoment-test-message-p "Message unpinned")))
  ;; A placeholder is refused before any request.
  (neoment-actions-test
    (neoment-actions-test-msg "$p" "@alice:s" "placeholder" 0 :placeholder t)
    (neoment-actions-test-render)
    (neoment-actions-test-goto "placeholder")
    (neoment-room-toggle-pin)
    (should (neoment-test-message-p "This message is not loaded yet"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-toggle-pin-send-server-error ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (eq (plist-get args :method) 'put)
                '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too many requests"))
              '(:ok ((pinned))))))
    (neoment-actions-test-goto "hello")
    (neoment-room-toggle-pin)
    (should (seq-some (lambda (m) (string-prefix-p "[Neoment] Failed to pin messages: " m))
                      neoment-test--messages))
    (should-not (neoment-test-message-p "Message pinned"))))

(ert-deftest neoment-actions-list-pinned-transient-event-error ()
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a" "$far"))))
             ("/event/%24far" . (:error (:status 502 :error "Bad gateway"))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      (should (equal candidates '("[Unavailable message] $far"
                                  "2026-11-23 09:00  Alice: hello")))
      (should (equal (car jumps) '("$far" :unavailable))))))

(ert-deftest neoment-actions-list-pinned-loading-message ()
  ;; Shown before fetching unloaded events, before the question.
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a" "$far"))))
             ("/event/%24far" . (:error (:status 404 :errcode "M_NOT_FOUND"))))))
    (neoment-actions-test-pinned-list
      (let ((shown nil))
        (setq answer (lambda (c)
                       (setq shown (neoment-test-message-p "Loading pinned messages..."))
                       (car c)))
        (neoment-room-list-pinned)
        (should shown))))
  ;; Not when every pinned event is loaded.
  (neoment-actions-test
    (neoment-actions-test-standard)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a" "$b")))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      (should candidates)
      (should-not (neoment-test-message-p "Loading pinned messages...")))))

(ert-deftest neoment-actions-pin-notice-loading-message ()
  (neoment-actions-test
    (neoment-actions-test-msg "$n" "@bob:s" "Bob pinned a message" 0
                              :is-state t :pinned-id "$far")
    (neoment-actions-test-render)
    (let ((order nil))
      (setq neoment-actions-test--http
            (lambda (args)
              (when (string-search "/event/%24far" (plist-get args :url))
                (push (if (neoment-test-message-p "Loading pinned messages...")
                          'loading-shown
                        'loading-missing)
                      order))
              '(:error (:status 404 :errcode "M_NOT_FOUND"))))
      (neoment-actions-test-goto "Bob pinned")
      (neoment-room-goto-pinned-at-point)
      (should (equal order '(loading-shown)))
      ;; Replaced by the outcome.
      (should (equal (car (last neoment-test--messages))
                     "[Neoment] The pinned message is not available")))))

(ert-deftest neoment-actions-list-pinned-long-label ()
  (neoment-actions-test
    (neoment-actions-test-msg "$a" "@alice:s" (concat (make-string 100 ?x) "\nsecond") 0)
    (neoment-actions-test-render)
    (setq neoment-actions-test--http
          (neoment-actions-test-pin-route
           `((,neoment-actions-test-pin-state . (:ok ((pinned "$a")))))))
    (neoment-actions-test-pinned-list
      (neoment-room-list-pinned)
      (should (equal candidates
                     (list (concat "2026-11-23 09:00  Alice: " (make-string 79 ?x) "…")))))))

(ert-deftest neoment-room-menu-pin-keys ()
  (should (eq (neoment-actions-test-menu-command "x") 'neoment-room-toggle-pin))
  (should (eq (neoment-actions-test-menu-command "v") 'neoment-room-list-pinned))
  (should (memq 'neoment-room--may-pin-p
                (flatten-tree (transient-get-suffix 'neoment-room-menu "x"))))
  (should-not (memq 'neoment-room--may-pin-p
                    (flatten-tree (transient-get-suffix 'neoment-room-menu "v"))))
  (neoment-actions-test
    ;; Unknown power levels: allowed, the server decides.
    (should (neoment-room--may-pin-p))
    (setf (neoment-room-power-levels room) (neoment-power-levels-from-content nil))
    (should-not (neoment-room--may-pin-p))
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content
           '((users . ((@me:s . 50))))))
    (should (neoment-room--may-pin-p))))

(ert-deftest neoment-room-menu-upgrade ()
  (should (eq (neoment-actions-test-menu-command "^") 'neoment-room-upgrade))
  (should (memq 'neoment-room--may-upgrade-p
                (flatten-tree (transient-get-suffix 'neoment-room-menu "^"))))
  (neoment-actions-test
    (let ((transient--original-buffer (current-buffer)))
      ;; Unknown power levels: allowed, the server decides.
      (should (neoment-room--may-upgrade-p))
      (setf (neoment-room-power-levels room)
            (neoment-power-levels-from-content
             '((users . ((@me:s . 50))) (events . ((m.room.tombstone . 100))))))
      (should-not (neoment-room--may-upgrade-p))
      (setf (neoment-room-power-levels room)
            (neoment-power-levels-from-content '((users . ((@me:s . 100))))))
      (should (neoment-room--may-upgrade-p))
      (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
      (should-not (neoment-room--may-upgrade-p)))))

(ert-deftest neoment-room-upgrade-from-room-buffer ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) 'pending))
    (let ((neoment-moderation--room-versions nil))
      (call-interactively (neoment-actions-test-menu-command "^")))
    (should (equal (plist-get (car (last neoment-test--requests)) :url)
                   "https://hs.example/_matrix/client/v3/capabilities"))))

;;;; Local echoes (issue #328)

(defmacro neoment-actions-echo-test (state &rest body)
  "Run BODY as `neoment-actions-test' with point on the echo `**hello**'.
STATE is `sending', `sent' or `failed'.  Requests are not answered."
  (declare (indent 1))
  `(neoment-actions-test
     (setq neoment-actions-test--http (lambda (_) 'pending))
     (neoment-actions-test-msg "$a" "@alice:s" "from alice" 0)
     (let ((echo (neoment-test-send "**hello**")))
       (pcase ,state
         ('sent (neoment-test-answer-send 0 '(:ok ((event_id . "$1")))))
         ('failed (neoment-test-answer-send 0 '(:error (:status 500 :error "nope")))))
       (should (eq (neoment-echo-state echo) ,state))
       (neoment-actions-test-render)
       (neoment-actions-test-goto "**hello**")
       (setq neoment-test--messages nil
             neoment-test--requests nil)
       ,@body)))

(ert-deftest neoment-actions-echo-refuses-commands ()
  (require 'neoment-media)
  (dolist (state '(sending sent failed))
    (neoment-actions-echo-test state
      (let ((buffers (buffer-list)))
        (dolist (key '("r" "e" "t" "a" "A" "d" "w" "m" "x" "V" "W" "o" "O" "s" "R" "TAB"
                       "!"))
          (ert-info ((format "%s on a %s message" key state))
            (setq neoment-test--messages nil)
            (call-interactively (keymap-lookup neoment-room-mode-map key))
            (should (equal neoment-test--messages
                           '("[Neoment] This message is not in the room yet")))))
        (should-not neoment-test--requests)
        (should-not (seq-difference (seq-filter #'buffer-live-p (buffer-list)) buffers))))))

(ert-deftest neoment-actions-echo-navigation-and-moderation ()
  (neoment-actions-echo-test 'failed
    (neoment-room-previous-message)
    (should (looking-at-p "from alice"))
    (neoment-room-next-message)
    (should (looking-at-p "\\*\\*hello"))
    (should-not neoment-test--messages)
    ;; Off a message, a member is asked for.
    (should-not (neoment-room--moderation-target))
    (should-not neoment-test--messages)
    ;; The failed message is not used by a new one.
    (let ((compose (progn (neoment-room-compose) (current-buffer))))
      (should (eq major-mode 'neoment-compose-mode))
      (should (string-empty-p (buffer-string)))
      (should-not neoment-test--requests)
      (kill-buffer compose))))

(ert-deftest neoment-actions-echo-copy ()
  (dolist (state '(sending failed))
    (neoment-actions-echo-test state
      (kill-ring-save (line-beginning-position) (point-max))
      (should (equal (string-trim (substring-no-properties (current-kill 0)))
                     "**hello**")))))

(ert-deftest neoment-actions-send-again ()
  (neoment-actions-echo-test 'failed
    ;; On the reason line.
    (forward-line 1)
    (should (looking-at-p "Not sent: nope"))
    (neoment-room-send-again)
    (should (eq (neoment-echo-state echo) 'sending))
    (should (= (length neoment-test--requests) 1))
    (should (string-suffix-p (neoment-echo-txn-id echo)
                             (car (neoment-test-request-urls))))
    (neoment-actions-test-render)
    (should (string-search "**hello** (sending...)" (buffer-string)))))

(ert-deftest neoment-actions-send-again-not-allowed ()
  (neoment-actions-echo-test 'failed
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content '((events_default . 50))))
    (neoment-room-send-again)
    (should (neoment-test-message-p "You do not have permission to post to this room"))
    (should-not neoment-test--requests)
    (should (eq (neoment-echo-state echo) 'failed))
    (should (neoment-echo-in-room "!r:s"))))

(ert-deftest neoment-actions-discard-unsent ()
  (neoment-actions-echo-test 'failed
    (neoment-room-discard-unsent)
    (should (neoment-test-message-p "Message discarded; its text is in the kill ring"))
    (should-not neoment-test--requests)
    (neoment-actions-test-render)
    (should-not (string-search "hello" (buffer-string)))
    (neoment-room-compose)
    (yank)
    (should (equal (buffer-string) "**hello**"))
    (kill-buffer)))

(ert-deftest neoment-actions-unsent-keys-elsewhere ()
  (dolist (command '(neoment-room-send-again neoment-room-discard-unsent))
    (dolist (state '(sending sent))
      (neoment-actions-echo-test state
        (funcall command)
        (should (equal neoment-test--messages
                       '("[Neoment] This message is already being sent")))
        (should-not neoment-test--requests)
        (should (neoment-echo-in-room "!r:s"))))
    (neoment-actions-echo-test 'failed
      (neoment-actions-test-goto "from alice")
      (funcall command)
      (should (equal neoment-test--messages
                     '("[Neoment] No unsent message under the cursor")))
      (should (neoment-echo-in-room "!r:s"))
      (should-not neoment-test--requests))))

(ert-deftest neoment-room-menu-unsent-keys ()
  (should (eq (keymap-lookup neoment-room-mode-map "y") 'neoment-room-send-again))
  (should (eq (keymap-lookup neoment-room-mode-map "k") 'neoment-room-discard-unsent))
  (dolist (key '("y" "k"))
    (should (memq 'neoment-room--menu-unsent-p
                  (flatten-tree (transient-get-suffix 'neoment-room-menu key)))))
  (dolist (state '(sending sent failed))
    (neoment-actions-echo-test state
      (let ((transient--original-buffer (current-buffer)))
        (should (eq (and (neoment-room--menu-unsent-p) t) (eq state 'failed)))
        (neoment-actions-test-goto "from alice")
        (should-not (neoment-room--menu-unsent-p))))))

(ert-deftest neoment-actions-forward-echo ()
  (neoment-actions-test
    (setq neoment-actions-test--http (lambda (_) 'pending))
    (let ((target (neoment-get-room "!t:s")))
      (setf (neoment-room-name target) "target"
            (neoment-room-encryption target) 'unencrypted)
      (puthash "@me:s" t (neoment-room-members target)))
    (neoment-actions-test-standard)
    (neoment-actions-test-goto "mine")
    (cl-letf (((symbol-function 'neoment-room-open) #'ignore)
              (neoment-room-picker-function
               (lambda (_items callback _p) (funcall callback "!t:s"))))
      (neoment-room-forward))
    (should-not (neoment-echo-in-room "!r:s"))
    (should (string-search "mine (sending...)" (neoment-room-render "!t:s")))
    (neoment-test-answer-send 0 '(:error (:status 500 :error "nope")))
    (should (neoment-test-message-p "Message to target not sent: nope"))
    (should (string-search "mine\nNot sent: nope." (neoment-room-render "!t:s")))
    (neoment-compose-send-echo (car (neoment-echo-in-room "!t:s")))
    (let ((sends (neoment-test-requests-to "/send/")))
      (should (= (length sends) 2))
      (should (equal (plist-get (car sends) :url) (plist-get (cadr sends) :url))))))

;;;; Stickers

(defun neoment-actions-test-sticker-pack ()
  "Give the user a pack with the stickers `wave' and `hi'."
  (neoment-client-set-image-pack-data
   "im.ponies.user_emotes"
   '((images . ((wave . ((url . "mxc://s/w")))
                (hi . ((url . "mxc://s/h") (body . "Hi"))))))))

(defun neoment-actions-test-sticker-puts ()
  "Return the sticker requests sent, as (URL . JSON)."
  (mapcar (lambda (r) (cons (plist-get r :url) (plist-get r :json)))
          (seq-filter (lambda (r) (string-search "/send/m.sticker/" (plist-get r :url)))
                      neoment-test--requests)))

(defmacro neoment-actions-test-choosing-sticker (choice &rest body)
  "Run BODY answering `completing-read' with CHOICE.
The prompts asked are bound to `asked', newest first."
  (declare (indent 1))
  `(let ((asked nil))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt collection &rest _)
                  (push prompt asked)
                  (should (eq (alist-get 'category
                                         (cdr (funcall collection "" nil 'metadata)))
                              'neoment-sticker))
                  ,choice))
               ((symbol-function 'y-or-n-p)
                (lambda (prompt) (push prompt asked) nil))
               ((symbol-function 'neoment--defer)
                (lambda (fn &rest args) (apply fn args))))
       ,@body)))

(ert-deftest neoment-actions-send-sticker ()
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (neoment-actions-test-choosing-sticker "wave"
      (call-interactively #'neoment-room-send-sticker)
      (should (equal asked '("Sticker: "))))
    (let ((put (car (neoment-actions-test-sticker-puts))))
      (should (string-search "/rooms/%21r%3As/send/m.sticker/" (car put)))
      (should (equal (cdr put) '((body . "wave") (url . "mxc://s/w") (info)
                                 (m.mentions))))
      ;; Not a reply: `m.mentions' is `{}', mentioning nobody.
      (should (string-search "\"m.mentions\":{}" (neoment-json-encode (cdr put))))))
  ;; The menu and the room key run it.
  (should (eq (keymap-lookup neoment-room-mode-map "S") 'neoment-room-send-sticker)))

(ert-deftest neoment-actions-send-sticker-reply-and-thread ()
  ;; C-u replies to the message at point.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (neoment-actions-test-standard)
    (neoment-actions-test-goto-id "$a")
    (neoment-actions-test-choosing-sticker "hi"
      (let ((current-prefix-arg '(4)))
        (call-interactively #'neoment-room-send-sticker)))
    (let ((json (cdar (neoment-actions-test-sticker-puts))))
      (should (equal (alist-get 'body json) "Hi"))
      (should (equal (alist-get 'm.relates_to json)
                     '((m.in_reply_to . ((event_id . "$a"))))))
      ;; The replied-to sender is mentioned, so the reply notifies them.
      (should (equal (alist-get 'm.mentions json)
                     '((user_ids . ["@alice:s"]))))))
  ;; In a thread buffer the sticker goes to the thread.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (neoment-actions-test-with-other-buffers (thread _other)
      (with-current-buffer thread
        (neoment-actions-test-choosing-sticker "wave"
          (call-interactively #'neoment-room-send-sticker))))
    (should (equal (alist-get 'm.relates_to (cdar (neoment-actions-test-sticker-puts)))
                   '((rel_type . "m.thread") (event_id . "$root")
                     (is_falling_back . t))))))

(ert-deftest neoment-actions-send-sticker-refusals ()
  ;; No sticker permission: nothing asked or sent.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
          (neoment-power-levels-from-content
           '((events_default . 0) (events . ((m.sticker . 50))))))
    (should (neoment-room-can-send-p (neoment-get-room "!r:s") "m.room.message"))
    (neoment-actions-test-choosing-sticker "wave"
      (call-interactively #'neoment-room-send-sticker)
      (should-not asked))
    (should (neoment-test-message-p
             "You do not have permission to send stickers in this room"))
    (should-not neoment-test--requests)
    ;; Messages keep their own check and message.
    (should (neoment-room--ensure-can-post "!r:s")))
  (neoment-actions-test
    (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
          (neoment-power-levels-from-content '((events_default . 50))))
    (should-not (neoment-room--ensure-can-post "!r:s"))
    (should (neoment-test-message-p neoment-no-post-permission-message)))
  ;; No candidates: nothing asked or sent.
  (neoment-actions-test
    (neoment-actions-test-choosing-sticker "wave"
      (call-interactively #'neoment-room-send-sticker)
      (should-not asked))
    (should (neoment-test-message-p "No stickers in your image packs"))
    (should-not neoment-test--requests))
  ;; C-u off a message stops.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (goto-char (point-max))
    (neoment-actions-test-choosing-sticker "wave"
      (let ((current-prefix-arg '(4)))
        (call-interactively #'neoment-room-send-sticker))
      (should-not asked))
    (should-not neoment-test--requests)))

(ert-deftest neoment-actions-send-sticker-fetches-unknown-packs ()
  (neoment-actions-test
    (setf (neoment-room-image-packs (neoment-get-room "!r:s")) 'unknown)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (string-suffix-p "/state" (plist-get args :url))
                '(:ok (((type . "im.ponies.room_emotes") (state_key . "") (event_id . "$p")
                        (content . ((images . ((cat . ((url . "mxc://s/c"))))))))))
              '(:ok ((event_id . "$new"))))))
    (neoment-actions-test-choosing-sticker "cat"
      (call-interactively #'neoment-room-send-sticker))
    (should (equal (alist-get 'url (cdar (neoment-actions-test-sticker-puts)))
                   "mxc://s/c")))
  ;; A failed fetch leaves the other sources.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (setf (neoment-room-image-packs (neoment-get-room "!r:s")) 'unknown)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (string-suffix-p "/state" (plist-get args :url))
                '(:error (:status 500 :error "Boom"))
              '(:ok ((event_id . "$new"))))))
    (neoment-actions-test-choosing-sticker "wave"
      (call-interactively #'neoment-room-send-sticker))
    (should (neoment-actions-test-sticker-puts))
    (should-not (seq-find (lambda (m) (string-search "Boom" m)) neoment-test--messages))))

(ert-deftest neoment-actions-send-sticker-preview ()
  ;; Declined: nothing sent.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (let ((neoment-sticker-preview t))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc callback) (funcall callback '(:error "no")))))
        (neoment-actions-test-choosing-sticker "wave"
          (call-interactively #'neoment-room-send-sticker)
          (should (equal asked '("Send sticker wave? " "Sticker: "))))))
    (should-not (neoment-actions-test-sticker-puts)))
  ;; Confirmed: sent.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (let ((neoment-sticker-preview t))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc callback) (funcall callback '(:error "no"))))
                ((symbol-function 'completing-read) (lambda (&rest _) "wave"))
                ((symbol-function 'y-or-n-p) (lambda (_) t))
                ((symbol-function 'neoment--defer)
                 (lambda (fn &rest args) (apply fn args))))
        (call-interactively #'neoment-room-send-sticker)))
    (should (neoment-actions-test-sticker-puts))))

(ert-deftest neoment-actions-send-sticker-prompts-deferred ()
  ;; The prompts after a fetch and after the preview download wait for
  ;; the command loop, and run only while the buffer and client last.
  (neoment-actions-test
    (neoment-actions-test-sticker-pack)
    (setf (neoment-room-image-packs (neoment-get-room "!r:s")) 'unknown)
    (setq neoment-actions-test--http
          (lambda (args)
            (if (string-suffix-p "/state" (plist-get args :url))
                '(:ok nil)
              '(:ok ((event_id . "$new"))))))
    (let ((deferred nil)
          (neoment-sticker-preview t)
          (asked nil))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (fn &rest args) (push (cons fn args) deferred)))
                ((symbol-function 'completing-read)
                 (lambda (prompt &rest _) (push prompt asked) "wave"))
                ((symbol-function 'y-or-n-p)
                 (lambda (prompt) (push prompt asked) t))
                ((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc callback) (funcall callback '(:error "no")))))
        (call-interactively #'neoment-room-send-sticker)
        ;; The fetch answered, but nothing was asked from its callback.
        (should-not asked)
        (should (= (length deferred) 1))
        (let ((next (pop deferred))) (apply (car next) (cdr next)))
        (should (equal asked '("Sticker: ")))
        ;; The download answered; the confirmation waits too.
        (should (= (length deferred) 1))
        (should-not (neoment-actions-test-sticker-puts))
        (let ((next (pop deferred))) (apply (car next) (cdr next)))
        (should (equal asked '("Send sticker wave? " "Sticker: ")))
        (should (neoment-actions-test-sticker-puts)))))
  ;; A buffer killed, or a client changed, before the prompt: nothing.
  (dolist (change '(kill client))
    (neoment-actions-test
      (neoment-actions-test-sticker-pack)
      (let ((deferred nil)
            (asked nil))
        (cl-letf (((symbol-function 'neoment--defer)
                   (lambda (fn &rest args) (push (cons fn args) deferred)))
                  ((symbol-function 'completing-read)
                   (lambda (prompt &rest _) (push prompt asked) "wave")))
          (call-interactively #'neoment-room-send-sticker)
          (should (= (length deferred) 1))
          (let ((neoment--client (if (eq change 'client)
                                     (neoment-client--create)
                                   neoment--client)))
            (when (eq change 'kill)
              (kill-buffer (current-buffer)))
            (let ((next (pop deferred))) (apply (car next) (cdr next))))
          (should-not asked)
          (should-not (neoment-actions-test-sticker-puts))))))
  ;; Quitting the prompt cancels quietly; an error is shown, not raised.
  (dolist (case '((quit) (error "Boom")))
    (neoment-actions-test
      (neoment-actions-test-sticker-pack)
      (let ((deferred nil))
        (cl-letf (((symbol-function 'neoment--defer)
                   (lambda (fn &rest args) (push (cons fn args) deferred)))
                  ((symbol-function 'completing-read)
                   (lambda (&rest _) (signal (car case) (cdr case)))))
          (call-interactively #'neoment-room-send-sticker)
          (let ((next (pop deferred))) (apply (car next) (cdr next)))
          (should-not (neoment-actions-test-sticker-puts))
          (should (eq (and (seq-find (lambda (m) (string-search "Boom" m))
                                     neoment-test--messages)
                           t)
                      (eq (car case) 'error))))))))

;;;; Open call

(defmacro neoment-actions-test-open-call (&rest body)
  "Run BODY in a room buffer of !abc:s, collecting browsed URLs in `urls'."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (let ((neoment--client nil)
           (neoment-client-room-changed-functions nil)
           (urls nil)
           (buffer (generate-new-buffer "neoment-call-test")))
       (neoment-test-new-client)
       (neoment-test-with-http (lambda (_) 'pending)
         (setf (neoment-room-name (neoment-get-room "!abc:s")) "abc")
         (neoment-room--setup-buffer buffer "!abc:s")
         (cl-letf (((symbol-function 'browse-url)
                    (lambda (url &rest _) (push url urls))))
           (unwind-protect
               (with-current-buffer buffer
                 (let ((inhibit-read-only t))
                   (erase-buffer)
                   (insert "line one\nline two\nline three\n"))
                 ,@body)
             (kill-buffer buffer)))))))

(ert-deftest neoment-actions-open-call ()
  (neoment-actions-test-open-call
    (should (eq (keymap-lookup neoment-room-mode-map "Z") #'neoment-room-open-call))
    (goto-char (point-min))
    (forward-line 1)
    (forward-char 3)
    (let ((point (point)))
      (call-interactively #'neoment-room-open-call)
      (should (= (point) point)))
    (should (equal urls '("https://app.element.io/#/room/%21abc%3As")))))

(ert-deftest neoment-actions-open-call-custom-format ()
  (neoment-actions-test-open-call
    (let ((neoment-call-url-format "https://call.example.org/room/%s"))
      (neoment-room-open-call))
    (should (equal urls '("https://call.example.org/room/%21abc%3As")))))

(ert-deftest neoment-actions-open-call-thread ()
  (neoment-actions-test-open-call
    (setq neoment--thread-root-id "$root")
    (neoment-room-open-call)
    (should (equal urls '("https://app.element.io/#/room/%21abc%3As")))))

(ert-deftest neoment-actions-open-call-menu ()
  (should (eq (neoment-actions-test-menu-command "Z") 'neoment-room-open-call))
  (should (member "Open call in browser"
                  (flatten-tree (transient-get-suffix 'neoment-room-menu "Z")))))

(provide 'neoment-actions-test)
;;; neoment-actions-test.el ends here
