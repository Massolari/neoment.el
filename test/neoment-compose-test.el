;;; neoment-compose-test.el --- Tests for compose and send  -*- lexical-binding: t; -*-

;;; Commentary:

;; Tasks 6.3 to 6.5 of the port: the compose buffer, mention completion
;; and the outgoing message payloads.

;;; Code:

(require 'test-helper)
(require 'neoment-compose)

(defmacro neoment-compose-test (&rest body)
  "Run BODY with a fresh client, room `room' (!r:s, \"dev\") and no network."
  (declare (indent 0))
  `(neoment-test-with-messages
     (let ((neoment--client nil))
       (neoment-test-new-client)
       (let ((room (neoment-get-room "!r:s")))
         (setf (neoment-room-name room) "dev")
         (dolist (u '(("@me:s" . "Me") ("@alice:s" . "Alice") ("@bob:s" . "Bob")))
           (puthash (car u) t (neoment-room-members room))
           (neoment-test-set-member-name "!r:s" (car u) (cdr u)))
         (neoment-test-with-http (lambda (_) '(:ok ((event_id . "$sent"))))
           ,@body)))))

;;;; 6.3 Buffer

(ert-deftest neoment-compose-buffer-names ()
  (neoment-compose-test
    (let ((msg (neoment-message--create :id "$m" :sender "@alice:s" :content "x")))
      (should (equal (neoment-compose-buffer-name "!r:s")
                     "*neoment-compose: Sending to dev*"))
      (should (equal (neoment-compose-buffer-name "!r:s" "$root")
                     "*neoment-compose: Sending to thread in dev*"))
      (should (equal (neoment-compose-buffer-name "!r:s" nil (list :type 'reply :message msg))
                     "*neoment-compose: Replying to Alice*"))
      (should (equal (neoment-compose-buffer-name "!r:s" nil (list :type 'replace :message msg))
                     "*neoment-compose: Editing message on dev*"))
      (should (equal (neoment-compose-buffer-name "!r:s" nil (list :type 'reply :message msg)
                                                  '(:filename "a.png"))
                     "*neoment-compose: Replying to Alice with the attachment a.png*"))
      (dolist (filename '(nil "" 5))
        (should (equal (neoment-compose-buffer-name "!r:s" nil nil
                                                    (list :url "mxc://s/a" :filename filename))
                       "*neoment-compose: Sending to dev with an attachment*"))))))

(ert-deftest neoment-compose-edit-prefill-and-cancel ()
  (neoment-compose-test
    (save-window-excursion
      (delete-other-windows)
      (let* ((room-window (selected-window))
             (msg (neoment-message--create :id "$m" :sender "@me:s" :content "hello\n\nworld"))
             (buffer (neoment-compose-open "!r:s" :relation (list :type 'replace :message msg))))
        (with-current-buffer buffer
          (should (eq major-mode 'neoment-compose-mode))
          (should (equal (buffer-string) "hello\nworld"))
          (should (= (point) (point-max)))
          (should (eq window-size-fixed 'height)))
        (should (eq (window-buffer (selected-window)) buffer))
        (should (= (window-height (selected-window)) 10))
        (neoment-compose-cancel)
        (should-not (buffer-live-p buffer))
        (should (eq (selected-window) room-window))
        (should (one-window-p))))))

;; Issue #126: an edit of an attachment is prefilled with its caption
;; only, and its buffer names the attachment.
(ert-deftest neoment-compose-edit-attachment-prefill ()
  (neoment-compose-test
    (save-window-excursion
      (let ((attachment '(:type image :url "mxc://s/a" :filename "a.png"
                                :mimetype "image/png")))
        (dolist (case '(("nice view" . "nice view") ("a.png" . "")))
          (let* ((msg (neoment-message--create :id "$m" :sender "@me:s"
                                               :content (car case)
                                               :attachment attachment))
                 (buffer (neoment-compose-open
                          "!r:s" :relation (list :type 'replace :message msg)
                          :attachment attachment)))
            (unwind-protect
                (with-current-buffer buffer
                  (should (equal (buffer-string) (cdr case)))
                  (should (equal neoment-compose--attachment attachment))
                  (should (equal (buffer-name)
                                 "*neoment-compose: Editing message on dev with the attachment a.png*")))
              (kill-buffer buffer))))
        ;; Without an attachment the file-name-like content is prefilled.
        (let* ((msg (neoment-message--create :id "$m" :sender "@me:s" :content "a.png"))
               (buffer (neoment-compose-open
                        "!r:s" :relation (list :type 'replace :message msg))))
          (unwind-protect
              (with-current-buffer buffer
                (should (equal (buffer-string) "a.png")))
            (kill-buffer buffer)))))))

(ert-deftest neoment-compose-empty-send-does-nothing ()
  (neoment-compose-test
    (save-window-excursion
      (let ((buffer (neoment-compose-open "!r:s")))
        (with-current-buffer buffer
          (insert "  \n ")
          (neoment-compose-send-and-close)
          (should (buffer-live-p buffer))
          (should (null neoment-test--requests)))
        (kill-buffer buffer)))))

(ert-deftest neoment-compose-send-closes-and-marks-read ()
  (neoment-compose-test
    (save-window-excursion
      (let ((buffer (neoment-compose-open "!r:s")))
        (with-current-buffer buffer
          (insert "line 1\nline 2")
          (neoment-compose-send-and-close))
        (should-not (buffer-live-p buffer))
        (let ((req (car neoment-test--requests)))
          (should (string-match-p "/rooms/%21r%3As/send/m.room.message/neoment-el-[0-9a-f-]+\\'"
                                  (plist-get req :url)))
          (should (equal (alist-get 'body (plist-get req :json)) "line 1\nline 2")))
        (should (equal (neoment-room-fully-read room) "$sent"))))
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "nope")))
      (neoment-compose-send "!r:s" "x"))
    (should (neoment-test-message-p "Error sending message: nope"))))

;;;; 6.4 Mentions

(ert-deftest neoment-compose-mention-completion ()
  (neoment-compose-test
    (with-temp-buffer
      (neoment-compose-mode)
      (setq neoment--room-id "!r:s")
      (insert "hi @ali")
      (let* ((capf (neoment-compose-mention-capf))
             (table (nth 2 capf))
             (annotate (plist-get (nthcdr 3 capf) :annotation-function)))
        (should (= (nth 0 capf) 4))
        (should (equal (all-completions "" table) '("@alice:s")))
        (should (equal (funcall annotate "@alice:s") " Alice")))
      (insert "\n@B")
      (should (equal (all-completions "" (nth 2 (neoment-compose-mention-capf))) '("@bob:s")))
      (insert " @")
      ;; Every member except the user.
      (should (equal (sort (all-completions "" (nth 2 (neoment-compose-mention-capf))) #'string<)
                     '("@alice:s" "@bob:s"))))))

;;;; Emoji completion

(defun neoment-compose-test-emoji-choose (candidate)
  "Choose CANDIDATE of the emoji completion at point, as a completion UI does."
  (let* ((capf (neoment-compose-emoji-capf))
         (exit (plist-get (nthcdr 3 capf) :exit-function)))
    (should (member candidate (completion-all-completions
                               (buffer-substring (nth 0 capf) (nth 1 capf))
                               (nth 2 capf) nil (- (point) (nth 0 capf)))))
    (delete-region (nth 0 capf) (nth 1 capf))
    (goto-char (nth 0 capf))
    (insert candidate)
    (funcall exit candidate 'finished)))

(defun neoment-compose-test-emoji-all (styles)
  "Return the emoji completions of the name before point under STYLES."
  (let* ((capf (neoment-compose-emoji-capf))
         (completion-styles styles)
         (all (completion-all-completions
               (buffer-substring (nth 0 capf) (nth 1 capf))
               (nth 2 capf) nil (- (point) (nth 0 capf)))))
    ;; Drop the base size at the end of the list.
    (when all (setcdr (last all) nil))
    all))

(ert-deftest neoment-compose-emoji-completion ()
  (with-temp-buffer
    (neoment-compose-mode)
    (insert "lol :joy")
    (let* ((capf (neoment-compose-emoji-capf))
           (props (nthcdr 3 capf))
           (annotate (plist-get props :annotation-function))
           (affix (plist-get props :affixation-function)))
      ;; The completed text is the name after the `:'.
      (should (= (nth 0 capf) 6))
      (should (= (nth 1 capf) (point)))
      (should (equal (funcall annotate "face_with_tears_of_joy") " 😂"))
      (should (equal (funcall annotate "cat_with_tears_of_joy") " 😹"))
      ;; Shown as `:<name>:' with the emoji.
      (should (equal (funcall affix '("face_with_tears_of_joy" "cat_with_tears_of_joy"))
                     '(("face_with_tears_of_joy" ":" ": 😂")
                       ("cat_with_tears_of_joy" ":" ": 😹"))))
      (should (eq (plist-get props :exclusive) 'no))
      (should (equal (completion-metadata-get
                      (completion-metadata "" (nth 2 capf) nil) 'category)
                     'neoment-emoji)))
    ;; A word inside the name matches under every common style.
    (dolist (styles '((basic) (substring) (partial-completion) (flex) (emacs22)
                      (basic partial-completion emacs22)))
      (let ((all (neoment-compose-test-emoji-all styles)))
        (should (member "face_with_tears_of_joy" all))
        (should (member "cat_with_tears_of_joy" all))))
    ;; Case does not matter.
    (insert " :JOY")
    (should (member "face_with_tears_of_joy" (neoment-compose-test-emoji-all '(basic))))
    ;; At the start of a line.
    (erase-buffer)
    (insert ":smi")
    (let ((all (neoment-compose-test-emoji-all '(basic))))
      (should all)
      (should (cl-every (lambda (c) (string-search "smi" c)) all)))))

(ert-deftest neoment-compose-emoji-table ()
  "The table holds every name, and narrows on the string it is given."
  (with-temp-buffer
    (neoment-compose-mode)
    (insert "lol :joy")
    (let ((table (nth 2 (neoment-compose-emoji-capf))))
      ;; Styles such as orderless query the table with "" and filter it.
      (let ((all (all-completions "" table)))
        (should (member "face_with_tears_of_joy" all))
        (should (member "thumbs_up" all)))
      ;; A UI queries the same table again as the user keeps typing.
      (should (member "joystick" (all-completions "joy" table)))
      (should-not (all-completions "joy_cat" table))
      ;; Completion never shortens the typed text.
      (should (equal (try-completion "thumbs_u" table) "thumbs_up"))
      (should (eq (try-completion "thumbs_up" table) t))
      (should (equal (try-completion "joy" table) "joystick"))
      (should (equal (completion-try-completion "joy" table nil 3) '("joy" . 3)))
      (should (test-completion "red_heart" table))
      (should-not (test-completion "red_he" table)))))

(ert-deftest neoment-compose-emoji-insert ()
  (with-temp-buffer
    (neoment-compose-mode)
    (insert "nice :thumbs")
    (neoment-compose-test-emoji-choose "thumbs_up")
    (should (equal (buffer-string) "nice 👍"))
    (erase-buffer)
    (insert ":red_he")
    (neoment-compose-test-emoji-choose "red_heart")
    (should (equal (buffer-string) (string #x2764 #xFE0F)))
    ;; With point inside the name, the whole name is replaced.
    (erase-buffer)
    (insert "nice :thumbs_up")
    (goto-char 10)
    (let ((capf (neoment-compose-emoji-capf)))
      (should (= (nth 0 capf) 7))
      (should (= (nth 1 capf) (point-max))))
    (neoment-compose-test-emoji-choose "thumbs_up")
    (should (equal (buffer-string) "nice 👍"))))

(ert-deftest neoment-compose-emoji-completion-at-point ()
  "`completion-at-point' inserts the emoji, not the shortcode."
  (cl-letf (((symbol-function 'minibuffer-message) #'ignore))
    (dolist (styles '((basic partial-completion emacs22) (substring) (basic)
                      (partial-completion) (flex)))
      (let ((completion-styles styles))
        (with-temp-buffer
          (neoment-compose-mode)
          (insert "hey :face_exhal")
          (completion-at-point)
          (should (equal (buffer-string)
                         (concat "hey " (string #x1F62E #x200D #x1F4A8))))
          ;; With several matches the typed text stays.
          (erase-buffer)
          (insert "lol :joy")
          (completion-at-point)
          (should (equal (buffer-string) "lol :joy"))
          ;; Point inside the name.
          (erase-buffer)
          (insert "nice :thumbs_up")
          (goto-char 10)
          (completion-at-point)
          (should (equal (buffer-string) "nice 👍")))))))

(ert-deftest neoment-compose-emoji-trigger ()
  (with-temp-buffer
    (neoment-compose-mode)
    (dolist (text '("10:30" "at 10:30" "https://ex" "see https://ex" ":D" "hi :D" "hi :)" ":)"
                    "a :j" "x:joy" ":-D" "hi :-P" "hi :-O" "a :--"))
      (erase-buffer)
      (insert text)
      (should-not (neoment-compose-emoji-capf)))))

(ert-deftest neoment-compose-mention-with-emoji-capf ()
  "Mention completion still applies with emoji completion registered."
  (neoment-compose-test
    (with-temp-buffer
      (neoment-compose-mode)
      (setq neoment--room-id "!r:s")
      (should (memq #'neoment-compose-emoji-capf completion-at-point-functions))
      (insert "hi @ali")
      (should-not (neoment-compose-emoji-capf))
      (completion-at-point)
      (should (equal (buffer-string) "hi @alice:s")))))

;;;; 6.5 Payloads

(ert-deftest neoment-compose-complete-by-room-name ()
  (neoment-compose-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "Ally")
    (neoment-test-set-member-name "!o:s" "@alice:s" "Alice" 5)
    (with-temp-buffer
      (neoment-compose-mode)
      (setq neoment--room-id "!r:s")
      (insert "@all")
      (let* ((capf (neoment-compose-mention-capf))
             (annotate (plist-get (nthcdr 3 capf) :annotation-function)))
        (should (equal (all-completions "" (nth 2 capf)) '("@alice:s")))
        (should (equal (funcall annotate "@alice:s") " Ally"))))))

(ert-deftest neoment-compose-mention-uses-room-name ()
  (neoment-compose-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "Ally")
    (neoment-test-set-member-name "!o:s" "@alice:s" "Alice" 5)
    (neoment-compose-send "!r:s" "hi @alice:s")
    (let ((json (plist-get (car (last neoment-test--requests)) :json)))
      (should (equal (alist-get 'formatted_body json)
                     "hi <a href=\"https://matrix.to/#/@alice:s\">Ally</a>")))))

(ert-deftest neoment-compose-mention-escapes-name ()
  ;; A display name is text: it can't inject HTML (#35 review).
  (neoment-compose-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "A</a><img src=x>&")
    (let ((c (neoment-compose-message-content "hi @alice:s" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c)
                     (concat "hi <a href=\"https://matrix.to/#/@alice:s\">"
                             "A&lt;/a&gt;&lt;img src=x&gt;&amp;</a>"))))))

(ert-deftest neoment-compose-payloads ()
  (neoment-compose-test
    ;; Known mention.
    (let ((c (neoment-compose-message-content "hi @alice:s" :room-id "!r:s")))
      (should (equal (alist-get 'msgtype c) "m.text"))
      (should (equal (alist-get 'body c) "hi @alice:s"))
      (should (equal (alist-get 'format c) "org.matrix.custom.html"))
      (should (equal (alist-get 'formatted_body c)
                     "hi <a href=\"https://matrix.to/#/@alice:s\">Alice</a>"))
      (should (equal (alist-get 'm.mentions c) '((user_ids . ["@alice:s"])))))
    ;; Unknown mention.
    (let ((c (neoment-compose-message-content "hi @stranger:s" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c) "hi @stranger:s"))
      (should-not (alist-get 'm.mentions c)))
    ;; Reply.
    (should (equal (alist-get 'm.relates_to (neoment-compose-message-content "x" :reply-to "$orig"))
                   '((m.in_reply_to . ((event_id . "$orig"))))))
    ;; Thread with reply.
    (should (equal (alist-get 'm.relates_to
                              (neoment-compose-message-content "x" :thread-root-id "$root"
                                                               :reply-to "$r"))
                   '((rel_type . "m.thread") (event_id . "$root")
                     (m.in_reply_to . ((event_id . "$r"))))))
    ;; Edit.
    (let ((c (neoment-compose-message-content "fixed" :replace "$m")))
      (should (equal (alist-get 'body c) "* fixed"))
      (should (equal (alist-get 'body (alist-get 'm.new_content c)) "fixed"))
      (should (equal (alist-get 'm.relates_to c) '((rel_type . "m.replace") (event_id . "$m")))))
    ;; Attachments.
    (let ((c (neoment-compose-message-content
              "caption" :attachment '(:filename "r.pdf" :url "mxc://s/f"
                                                :mimetype "application/pdf" :size 10))))
      (should (equal (alist-get 'msgtype c) "m.file"))
      (should (equal (alist-get 'filename c) "r.pdf"))
      (should (equal (alist-get 'url c) "mxc://s/f"))
      (should (equal (alist-get 'info c) '((mimetype . "application/pdf") (size . 10))))
      (should (equal (alist-get 'body c) "caption")))
    (should (equal (neoment-compose-msgtype "image/png") "m.image"))
    (should (equal (neoment-compose-msgtype "video/mp4") "m.video"))
    (should (equal (neoment-compose-msgtype "audio/ogg") "m.audio"))
    ;; A stale mimetype that is not a string gives m.file (issue #67).
    (should (equal (neoment-compose-msgtype 3) "m.file"))
    (should (equal (neoment-compose-msgtype :false) "m.file"))
    (should (equal (neoment-compose-msgtype '(:a 1)) "m.file"))
    ;; The attachment type wins over the mimetype (issue #98).
    (should (equal (neoment-compose-msgtype nil 'image) "m.image"))
    (should (equal (neoment-compose-msgtype nil 'video) "m.video"))
    (should (equal (neoment-compose-msgtype nil 'audio) "m.audio"))
    (should (equal (neoment-compose-msgtype "image/png" 'file) "m.file"))
    ;; Any other type falls back to the mimetype.
    (should (equal (neoment-compose-msgtype "video/mp4" 'location) "m.video"))
    (should (equal (neoment-compose-msgtype "video/mp4" "m.image") "m.video"))
    (should (equal (neoment-compose-msgtype "video/mp4" nil) "m.video"))
    ;; Every payload serialises.
    (should (stringp (neoment-json-encode
                      (neoment-compose-message-content
                       "hi @alice:s" :reply-to "$r" :thread-root-id "$t" :replace "$m"
                       :attachment '(:filename "a" :url "mxc://s/a" :mimetype "image/png")))))))

;;;; Attachment type and filename (issue #98)

(ert-deftest neoment-compose-attachment-type-without-filename ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "cap" :attachment '(:type image :url "mxc://s/a"))))
      (should (equal (alist-get 'msgtype c) "m.image"))
      (should (equal (alist-get 'url c) "mxc://s/a"))
      (should-not (assq 'filename c))
      (should-not (string-search "\"filename\"" (neoment-json-encode c))))
    ;; An empty or malformed filename is left out too.
    (dolist (name '("" 5 :false (:a 1)))
      (let ((c (neoment-compose-message-content
                "cap" :attachment `(:filename ,name :url "mxc://s/a"
                                              :mimetype "image/png"))))
        (should (equal (alist-get 'msgtype c) "m.image"))
        (should-not (assq 'filename c))
        (should-not (string-search "\"filename\"" (neoment-json-encode c)))))
    ;; An edit leaves it out of `m.new_content'.
    (let* ((c (neoment-compose-message-content
               "new caption" :replace "$m"
               :attachment '(:type image :url "mxc://s/a")))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'msgtype new) "m.image"))
      (should-not (assq 'filename new))
      (should-not (string-search "\"filename\"" (neoment-json-encode c)))
      (neoment-compose-test-should-be-text-fallback c))))

;;;; Edit with an attachment (issue #73)

(defun neoment-compose-test-should-be-text-fallback (c)
  "Check that C is the outer text fallback of an edit of $m to \"new caption\"."
  (should (equal (alist-get 'msgtype c) "m.text"))
  (should (equal (alist-get 'body c) "* new caption"))
  (should (equal (alist-get 'm.relates_to c)
                 '((rel_type . "m.replace") (event_id . "$m"))))
  (dolist (key '(filename url info))
    (should-not (assq key c)))
  ;; Edit rules hold with an attachment too: no relation inside
  ;; `m.new_content', and `m.mentions' at both levels.
  (should-not (assq 'm.relates_to (alist-get 'm.new_content c)))
  (should (assq 'm.mentions (alist-get 'm.new_content c)))
  (should (assq 'm.mentions c)))

(ert-deftest neoment-compose-attachment-with-relation ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "cap" :thread-root-id "$t"
              :attachment '(:filename "a" :url "mxc://s/a" :mimetype "image/png"))))
      (should (equal (alist-get 'msgtype c) "m.image"))
      (should (equal (alist-get 'url c) "mxc://s/a"))
      (should (equal (alist-get 'filename c) "a"))
      (should (equal (alist-get 'm.relates_to c)
                     '((rel_type . "m.thread") (event_id . "$t") (is_falling_back . t)))))
    (let ((c (neoment-compose-message-content
              "cap" :reply-to "$r"
              :attachment '(:filename "a" :url "mxc://s/a" :mimetype "image/png"))))
      (should (equal (alist-get 'msgtype c) "m.image"))
      (should (equal (alist-get 'url c) "mxc://s/a"))
      (should (equal (alist-get 'filename c) "a"))
      (should (equal (alist-get 'm.relates_to c)
                     '((m.in_reply_to . ((event_id . "$r")))))))))

(ert-deftest neoment-compose-edit-attachment-in-new-content ()
  (neoment-compose-test
    (let* ((c (neoment-compose-message-content
               "new caption" :replace "$m"
               :attachment '(:filename "r.pdf" :url "mxc://s/f"
                                       :mimetype "application/pdf" :size 10)))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'msgtype new) "m.file"))
      (should (equal (alist-get 'body new) "new caption"))
      (should (equal (alist-get 'filename new) "r.pdf"))
      (should (equal (alist-get 'url new) "mxc://s/f"))
      (should (equal (alist-get 'info new) '((mimetype . "application/pdf") (size . 10))))
      (neoment-compose-test-should-be-text-fallback c))
    (let* ((c (neoment-compose-message-content
               "new caption" :replace "$m"
               :attachment '(:filename "a.png" :url "mxc://s/a"
                                       :mimetype "image/png" :size 5)))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'msgtype new) "m.image"))
      (should (equal (alist-get 'url new) "mxc://s/a"))
      (neoment-compose-test-should-be-text-fallback c))))

(ert-deftest neoment-compose-edit-attachment-without-info ()
  (neoment-compose-test
    (let* ((c (neoment-compose-message-content
               "new caption" :replace "$m"
               :attachment '(:filename "x" :url "mxc://s/x")))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'msgtype new) "m.file"))
      (should (equal (alist-get 'info new) '((mimetype . :null) (size . :null))))
      (neoment-compose-test-should-be-text-fallback c)
      (should (stringp (neoment-json-encode c))))))

;;;; Optional attachment info (issue #126)

(ert-deftest neoment-compose-attachment-info-upload-only ()
  "A freshly uploaded attachment has exactly `mimetype' and `size'."
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "cap" :attachment '(:filename "a.png" :url "mxc://s/a"
                                            :mimetype "image/png" :size 5))))
      (should (equal (alist-get 'info c) '((mimetype . "image/png") (size . 5)))))))

(ert-deftest neoment-compose-attachment-info-dimensions-thumbnail ()
  (neoment-compose-test
    (let* ((c (neoment-compose-message-content
               "cap" :attachment '(:type video :filename "v.mp4" :url "mxc://s/v"
                                         :mimetype "video/mp4" :size 100
                                         :width 640 :height 480 :duration 5000
                                         :thumbnail (:mxc-url "mxc://s/t" :width 320
                                                              :height 240
                                                              :mimetype "image/jpeg"))))
           (info (alist-get 'info c))
           (json (neoment-json-encode c)))
      (should (equal info '((mimetype . "video/mp4") (size . 100)
                            (w . 640) (h . 480) (duration . 5000)
                            (thumbnail_url . "mxc://s/t")
                            (thumbnail_info . ((w . 320) (h . 240)
                                               (mimetype . "image/jpeg"))))))
      (should-not (string-search "{}" json))
      (should (string-search "\"thumbnail_url\":\"mxc://s/t\"" json)))
    ;; A thumbnail with only an mxc url has no `thumbnail_info'; one
    ;; without an mxc url is left out.
    (let ((info (alist-get 'info (neoment-compose-message-content
                                  "cap" :attachment '(:url "mxc://s/v"
                                                           :thumbnail (:mxc-url "mxc://s/t"))))))
      (should (equal (alist-get 'thumbnail_url info) "mxc://s/t"))
      (should-not (assq 'thumbnail_info info)))
    (let ((c (neoment-compose-message-content
              "cap" :attachment '(:url "mxc://s/v"
                                       :thumbnail (:mxc-url "https://x/t" :width 3)))))
      (should (equal (alist-get 'info c) '((mimetype . :null) (size . :null))))
      (should-not (string-search "{}" (neoment-json-encode c))))))

(ert-deftest neoment-compose-reply-uses-effective-id ()
  (neoment-compose-test
    (save-window-excursion
      (let* ((msg (neoment-message--create :id "$edit" :sender "@alice:s" :content "x"
                                           :edit-data '(:id "$orig" :timestamp 2)))
             (buffer (neoment-compose-open "!r:s" :relation (list :type 'reply :message msg))))
        (with-current-buffer buffer
          (insert "answer")
          (neoment-compose-send-and-close))
        (should (equal (neoment-json-get (plist-get (car neoment-test--requests) :json)
                                         'm.relates_to 'm.in_reply_to 'event_id)
                       "$orig"))))))

;;;; Reply mentions

(defun neoment-compose-test-send (text &rest open-args)
  "Send TEXT from a compose buffer opened with OPEN-ARGS; return the content."
  (save-window-excursion
    (with-current-buffer (apply #'neoment-compose-open "!r:s" open-args)
      (insert text)
      (neoment-compose-send-and-close)))
  (plist-get (car neoment-test--requests) :json))

(defun neoment-compose-test-reply (text sender)
  "Reply TEXT to a message from SENDER; return the sent content."
  (neoment-compose-test-send
   text :relation (list :type 'reply
                        :message (neoment-message--create :id "$orig" :sender sender
                                                          :content "x"))))

(ert-deftest neoment-compose-reply-mentions-sender ()
  (neoment-compose-test
    (should (equal (alist-get 'm.mentions (neoment-compose-test-reply "ok" "@bob:s"))
                   '((user_ids . ["@bob:s"]))))))

(ert-deftest neoment-compose-reply-sender-merged-with-body-mentions ()
  (neoment-compose-test
    (should (equal (alist-get 'm.mentions (neoment-compose-test-reply "hi @alice:s" "@bob:s"))
                   '((user_ids . ["@alice:s" "@bob:s"]))))))

(ert-deftest neoment-compose-reply-sender-already-mentioned ()
  (neoment-compose-test
    (should (equal (alist-get 'm.mentions (neoment-compose-test-reply "hi @bob:s" "@bob:s"))
                   '((user_ids . ["@bob:s"]))))))

(ert-deftest neoment-compose-reply-to-own-message-no-mentions ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-reply "ok" "@me:s")))
      (should (alist-get 'm.relates_to content))
      (should-not (alist-get 'm.mentions content)))))

(ert-deftest neoment-compose-thread-without-reply-no-mentions ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-send "ok" :thread-root-id "$root")))
      (should (equal (alist-get 'm.relates_to content)
                     '((rel_type . "m.thread") (event_id . "$root") (is_falling_back . t))))
      (should-not (alist-get 'm.mentions content)))))

;; A real reply inside a thread is not a fallback, so clients show it as a reply.
(ert-deftest neoment-compose-thread-reply-mentions-sender ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-send
                    "ok" :thread-root-id "$root"
                    :relation (list :type 'reply
                                    :message (neoment-message--create
                                              :id "$r" :sender "@bob:s" :content "x")))))
      (should (equal (alist-get 'm.mentions content) '((user_ids . ["@bob:s"]))))
      (should (equal (alist-get 'm.relates_to content)
                     '((rel_type . "m.thread") (event_id . "$root")
                       (m.in_reply_to . ((event_id . "$r")))))))))

;;;; Edit mentions

(defun neoment-compose-test-edit (replied &optional mentions text body)
  "Edit the user's own reply to REPLIED, mentioning MENTIONS, into TEXT.
TEXT defaults to \"fixed\" and BODY, the edited version's text, to
\"x\".  The compose buffer, prefilled with BODY, is replaced by TEXT,
so exactly TEXT is sent.  Return the sent content."
  (save-window-excursion
    (with-current-buffer
        (neoment-compose-open
         "!r:s" :relation
         (list :type 'replace
               :message (neoment-message--create :id "$m" :sender "@me:s"
                                                 :content (or body "x")
                                                 :mentions mentions
                                                 :replying-to replied)))
      (erase-buffer)
      (insert (or text "fixed"))
      (neoment-compose-send-and-close)))
  (plist-get (car neoment-test--requests) :json))

;; Editing a reply keeps the replied-to sender in `m.new_content'; it is
;; not newly mentioned when the reply already mentioned it.
(ert-deftest neoment-compose-edit-reply-keeps-sender-mention ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-edit
                    (neoment-message--create :id "$orig" :sender "@bob:s" :content "q")
                    '("@bob:s"))))
      (should (equal (alist-get 'm.mentions content) '((user_ids . []))))
      (should (equal (alist-get 'm.mentions (alist-get 'm.new_content content))
                     '((user_ids . ["@bob:s"])))))))

(ert-deftest neoment-compose-edit-reply-without-sender-mention ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-edit
                    (neoment-message--create :id "$orig" :sender "@bob:s" :content "q"))))
      (should (equal (alist-get 'm.mentions content) '((user_ids . ["@bob:s"]))))
      (should (equal (alist-get 'm.mentions (alist-get 'm.new_content content))
                     '((user_ids . ["@bob:s"])))))))

(ert-deftest neoment-compose-edit-no-reply-no-mentions ()
  (neoment-compose-test
    (dolist (replied (list nil (neoment-message--create :id "$orig" :placeholder t)))
      (let ((content (neoment-compose-test-edit replied)))
        (should (equal (alist-get 'm.mentions content) '((user_ids . []))))
        (should (equal (alist-get 'm.mentions (alist-get 'm.new_content content))
                       '((user_ids . []))))))))

(defun neoment-compose-test-placeholder ()
  "Return a placeholder for a replied-to message that is not loaded."
  (neoment-message--create :id "$orig" :placeholder t))

(defun neoment-compose-test-should-mentions (content top new)
  "Check that CONTENT mentions TOP at top level and NEW in `m.new_content'."
  (should (equal (alist-get 'm.mentions content) `((user_ids . ,top))))
  (should (equal (alist-get 'm.mentions (alist-get 'm.new_content content))
                 `((user_ids . ,new)))))

;; While the replied-to message is a placeholder, an edit keeps the
;; mentions the shown body does not name (the replied-to sender).
(ert-deftest neoment-compose-edit-unloaded-reply-keeps-sender ()
  (neoment-compose-test
    (neoment-compose-test-should-mentions
     (neoment-compose-test-edit (neoment-compose-test-placeholder) '("@bob:s") "fixed" "ok")
     [] ["@bob:s"])))

(ert-deftest neoment-compose-edit-unloaded-reply-sender-after-body-mentions ()
  (neoment-compose-test
    (neoment-compose-test-should-mentions
     (neoment-compose-test-edit (neoment-compose-test-placeholder) '("@bob:s")
                                "hi @alice:s" "ok")
     ["@alice:s"] ["@alice:s" "@bob:s"])))

;; Only an edit of a reply whose quote is a placeholder keeps unnamed
;; mentions: a non-reply drops them.
(ert-deftest neoment-compose-edit-non-reply-drops-unnamed-mention ()
  (neoment-compose-test
    (neoment-compose-test-should-mentions
     (neoment-compose-test-edit nil '("@carol:s") "fixed" "ok")
     [] [])))

;; With the quote loaded, only its sender is kept, not other unnamed
;; mentions.
(ert-deftest neoment-compose-edit-loaded-reply-drops-unnamed-mention ()
  (neoment-compose-test
    (neoment-compose-test-should-mentions
     (neoment-compose-test-edit
      (neoment-message--create :id "$orig" :sender "@bob:s" :content "q")
      '("@bob:s" "@carol:s") "fixed" "ok")
     [] ["@bob:s"])))

(ert-deftest neoment-compose-edit-unloaded-reply-drops-removed-mention ()
  (neoment-compose-test
    (save-window-excursion
      (with-current-buffer
          (neoment-compose-open
           "!r:s" :relation
           (list :type 'replace
                 :message (neoment-message--create
                           :id "$m" :sender "@me:s" :content "hi @alice:s"
                           :mentions '("@alice:s" "@bob:s")
                           :replying-to (neoment-compose-test-placeholder))))
        (should (equal (buffer-string) "hi @alice:s"))
        (erase-buffer)
        (insert "hi")
        (neoment-compose-send-and-close)))
    (neoment-compose-test-should-mentions
     (plist-get (car neoment-test--requests) :json) [] ["@bob:s"])))

(ert-deftest neoment-compose-kept-mentions-content ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "hi @alice:s" :room-id "!r:s" :replace "$m"
              :kept-mentions '("@bob:s") :replaced-mentions '("@bob:s"))))
      (neoment-compose-test-should-mentions c ["@alice:s"] ["@alice:s" "@bob:s"]))
    ;; Duplicates, non-strings and the current user are skipped.
    (let ((c (neoment-compose-message-content
              "hi @alice:s" :room-id "!r:s" :replace "$m"
              :kept-mentions '("@alice:s" 42 "@me:s" "@bob:s" "@bob:s"))))
      (neoment-compose-test-should-mentions
       c ["@alice:s" "@bob:s"] ["@alice:s" "@bob:s"]))))

;; Issue #88: an edit while the quote loads, then one after it loaded,
;; does not ping the replied-to sender.
(ert-deftest neoment-compose-edit-after-replied-message-loads ()
  (neoment-compose-test
    (let* ((replied (neoment-compose-test-placeholder))
           (msg (neoment-message--create :id "$m" :sender "@me:s" :content "ok"
                                         :mentions '("@bob:s") :replying-to replied)))
      (neoment-compose-test-send " fixed" :relation (list :type 'replace :message msg))
      (should (equal (neoment-message-mentions msg) '("@bob:s")))
      (setf (neoment-message-sender replied) "@bob:s"
            (neoment-message-content replied) "q"
            (neoment-message-placeholder replied) nil)
      (neoment-compose-test-send " again" :relation (list :type 'replace :message msg))
      (neoment-compose-test-should-mentions
       (plist-get (car neoment-test--requests) :json) [] ["@bob:s"]))))

(ert-deftest neoment-compose-edit-adds-mention ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-edit nil nil "hi @alice:s")))
      (should (equal (alist-get 'm.mentions content) '((user_ids . ["@alice:s"]))))
      (should (equal (alist-get 'm.mentions (alist-get 'm.new_content content))
                     '((user_ids . ["@alice:s"])))))))

(ert-deftest neoment-compose-edit-keeps-existing-mentions ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-edit nil '("@alice:s") "hello @alice:s")))
      (should (equal (alist-get 'm.mentions content) '((user_ids . []))))
      (should (equal (alist-get 'm.mentions (alist-get 'm.new_content content))
                     '((user_ids . ["@alice:s"])))))))

;; Only the newly mentioned users, in the order of `m.new_content'.
(ert-deftest neoment-compose-edit-new-mentions-keep-order ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content "@bob:s @alice:s" :replace "$m" :room-id "!r:s"
                                              :replaced-mentions '("@me:s"))))
      (should (equal (alist-get 'm.mentions c) '((user_ids . ["@bob:s" "@alice:s"])))))
    (let ((c (neoment-compose-message-content "@bob:s @alice:s" :replace "$m" :room-id "!r:s"
                                              :replaced-mentions '("@bob:s"))))
      (should (equal (alist-get 'm.mentions c) '((user_ids . ["@alice:s"])))))
    ;; An empty list still serialises as an array.
    (should (string-search
             "\"m.mentions\":{\"user_ids\":[]}"
             (neoment-json-encode (neoment-compose-message-content "x" :replace "$m"))))))

;; `m.new_content' always has `m.mentions', even with no mention.
(ert-deftest neoment-compose-edit-new-content-always-has-mentions ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content "x" :replace "$m")))
      (should (equal (alist-get 'm.mentions (alist-get 'm.new_content c))
                     '((user_ids . []))))
      (should (string-search
               "\"m.new_content\":{\"msgtype\":\"m.text\",\"body\":\"x\",\"format\":\"org.matrix.custom.html\",\"formatted_body\":\"x\",\"m.mentions\":{\"user_ids\":[]}}"
               (neoment-json-encode c))))
    ;; A new message without mentions still has no `m.mentions'.
    (should-not (alist-get 'm.mentions (neoment-compose-message-content "x")))))

;; Malformed REPLACED-MENTIONS are ignored instead of signalling.
(ert-deftest neoment-compose-edit-ignores-non-list-replaced-mentions ()
  (neoment-compose-test
    (dolist (bad '("@alice:s" [ "@alice:s" ] 42))
      (let ((c (neoment-compose-message-content "hi @alice:s" :replace "$m" :room-id "!r:s"
                                                :replaced-mentions bad)))
        (should (equal (alist-get 'm.mentions c) '((user_ids . ["@alice:s"]))))))))

;; A second edit sent before the first comes back through sync does not
;; ping the users the first one added again.
(ert-deftest neoment-compose-two-quick-edits-ping-once ()
  (neoment-compose-test
    (let ((msg (neoment-message--create :id "$m" :sender "@me:s" :content "hi")))
      (dolist (text '("hi @alice:s" "hey @alice:s"))
        (neoment-compose-test-send text :relation (list :type 'replace :message msg)))
      (should (equal (mapcar (lambda (r) (alist-get 'm.mentions (plist-get r :json)))
                             neoment-test--requests)
                     '(((user_ids . ["@alice:s"])) ((user_ids . [])))))
      (should (equal (neoment-message-mentions msg) '("@alice:s"))))))

;; A failed edit leaves the stored mentions alone, so a retry pings again.
(ert-deftest neoment-compose-failed-edit-keeps-mentions ()
  (neoment-compose-test
    (let ((msg (neoment-message--create :id "$m" :sender "@me:s" :content "hi"
                                        :mentions '("@bob:s"))))
      (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "nope")))
        (neoment-compose-test-send "hi @alice:s" :relation (list :type 'replace :message msg)))
      (should (equal (neoment-message-mentions msg) '("@bob:s"))))))

(ert-deftest neoment-compose-edit-from-thread ()
  (neoment-compose-test
    (let ((content (neoment-compose-test-send
                    "fixed" :thread-root-id "$root"
                    :relation (list :type 'replace
                                    :message (neoment-message--create
                                              :id "$m" :sender "@me:s" :content "x")))))
      (should-not (alist-get 'm.relates_to (alist-get 'm.new_content content)))
      (should (equal (alist-get 'm.relates_to content)
                     '((rel_type . "m.replace") (event_id . "$m")))))))

;;;; Attachment with a blank caption (issue #112)

(defun neoment-compose-test-should-be-bare-attachment (c name)
  "Check that C has body NAME, no HTML, and serialises."
  (should (equal (alist-get 'body c) name))
  (should-not (assq 'format c))
  (should-not (assq 'formatted_body c))
  (should (stringp (neoment-json-encode c))))

(ert-deftest neoment-compose-attachment-blank-caption ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "" :attachment '(:filename "a.png" :url "mxc://s/a"
                                         :mimetype "image/png" :size 5))))
      (should (equal (alist-get 'msgtype c) "m.image"))
      (should (equal (alist-get 'filename c) "a.png"))
      (neoment-compose-test-should-be-bare-attachment c "a.png"))
    ;; Whitespace and newlines only count as blank.
    (let ((c (neoment-compose-message-content
              "  \n\t \n" :attachment '(:filename "r.pdf" :url "mxc://s/f"
                                                  :mimetype "application/pdf"))))
      (should (equal (alist-get 'msgtype c) "m.file"))
      (neoment-compose-test-should-be-bare-attachment c "r.pdf"))
    ;; A real caption keeps its HTML.
    (let ((c (neoment-compose-message-content
              "look **here**" :attachment '(:filename "a.png" :url "mxc://s/a"
                                                      :mimetype "image/png"))))
      (should (equal (alist-get 'body c) "look **here**"))
      (should (equal (alist-get 'format c) "org.matrix.custom.html"))
      (should (string-match-p "<strong>here</strong>" (alist-get 'formatted_body c)))
      (should (stringp (neoment-json-encode c))))
    ;; No usable filename.
    (dolist (attachment '((:url "mxc://s/x" :mimetype "image/png")
                          (:filename "" :url "mxc://s/x")
                          (:filename " " :url "mxc://s/x")
                          (:filename " \n\t" :url "mxc://s/x")
                          (:filename :null :url "mxc://s/x")))
      (let ((c (neoment-compose-message-content "" :attachment attachment)))
        (should (equal (alist-get 'body c) "attachment"))
        (should-not (assq 'format c))
        (should-not (assq 'formatted_body c))))))

(ert-deftest neoment-compose-attachment-blank-caption-no-mentions ()
  ;; The filename is not scanned for mentions.
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              " " :room-id "!r:s"
              :attachment '(:filename "@alice:s" :url "mxc://s/a"))))
      (neoment-compose-test-should-be-bare-attachment c "@alice:s")
      (should-not (assq 'm.mentions c)))))

(ert-deftest neoment-compose-edit-attachment-blank-caption ()
  (neoment-compose-test
    (let* ((c (neoment-compose-message-content
               "" :replace "$m"
               :attachment '(:filename "r.pdf" :url "mxc://s/f"
                                       :mimetype "application/pdf" :size 10)))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'body c) "* r.pdf"))
      (should (equal (alist-get 'msgtype c) "m.text"))
      (should (equal (alist-get 'msgtype new) "m.file"))
      (should (assq 'm.mentions new))
      (should (equal (alist-get 'm.relates_to c)
                     '((rel_type . "m.replace") (event_id . "$m"))))
      (neoment-compose-test-should-be-bare-attachment new "r.pdf")
      (should (stringp (neoment-json-encode c))))))

(ert-deftest neoment-compose-reply-attachment-blank-caption ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "" :reply-to "$r" :reply-sender "@alice:s"
              :attachment '(:filename "a.png" :url "mxc://s/a" :mimetype "image/png"))))
      (neoment-compose-test-should-be-bare-attachment c "a.png")
      (should (equal (alist-get 'm.mentions c) '((user_ids . ["@alice:s"]))))
      (should (equal (alist-get 'm.relates_to c)
                     '((m.in_reply_to . ((event_id . "$r")))))))))

(ert-deftest neoment-compose-thread-attachment-blank-caption ()
  (neoment-compose-test
    ;; Thread message that is not a real reply: falls back.
    (let ((c (neoment-compose-message-content
              "" :thread-root-id "$t"
              :attachment '(:filename "a.png" :url "mxc://s/a" :mimetype "image/png"))))
      (should (equal (alist-get 'msgtype c) "m.image"))
      (neoment-compose-test-should-be-bare-attachment c "a.png")
      (should (equal (alist-get 'm.relates_to c)
                     '((rel_type . "m.thread") (event_id . "$t") (is_falling_back . t)))))
    ;; A real reply inside a thread is not a fallback.
    (let ((c (neoment-compose-message-content
              "  " :thread-root-id "$t" :reply-to "$r"
              :attachment '(:filename "r.pdf" :url "mxc://s/f"
                                      :mimetype "application/pdf"))))
      (should (equal (alist-get 'msgtype c) "m.file"))
      (neoment-compose-test-should-be-bare-attachment c "r.pdf")
      (should (equal (alist-get 'm.relates_to c)
                     '((rel_type . "m.thread") (event_id . "$t")
                       (m.in_reply_to . ((event_id . "$r")))))))))

(ert-deftest neoment-compose-send-attachment-empty-buffer ()
  (neoment-compose-test
    (let ((sent nil))
      (cl-letf (((symbol-function 'neoment-api-send-event)
                 (lambda (_room-id _type content &optional _callback)
                   (setq sent content))))
        (save-window-excursion
          (let ((buffer (neoment-compose-open
                         "!r:s" :attachment '(:filename "a.png" :url "mxc://s/a"
                                                        :mimetype "image/png" :size 5))))
            (with-current-buffer buffer
              (neoment-compose-send-and-close))
            (should-not (buffer-live-p buffer)))))
      (should sent)
      (should (equal (alist-get 'msgtype sent) "m.image"))
      (should (equal (alist-get 'filename sent) "a.png"))
      (neoment-compose-test-should-be-bare-attachment sent "a.png"))))

;;;; Send permission

(ert-deftest neoment-compose-send-refused-after-permission-lost ()
  (neoment-compose-test
    (save-window-excursion
      (let ((buffer (neoment-compose-open "!r:s")))
        (unwind-protect
            (with-current-buffer buffer
              (insert "hello")
              ;; The power levels change while the user writes.
              (setf (neoment-room-power-levels room)
                    (neoment-power-levels-from-content '((events_default . 50))))
              (neoment-compose-send-and-close)
              (should (buffer-live-p buffer))
              (should (equal (buffer-string) "hello"))
              (should-not neoment-test--requests)
              (should (neoment-test-message-p
                       "You do not have permission to post to this room")))
          (when (buffer-live-p buffer) (kill-buffer buffer)))))))

(provide 'neoment-compose-test)
;;; neoment-compose-test.el ends here
