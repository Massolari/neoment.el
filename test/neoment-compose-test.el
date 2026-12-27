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
         (setf (neoment-room-encryption room) 'unencrypted)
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
          (should (equal (buffer-string) "hello\n\nworld"))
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

;; Issue #146: an edit is prefilled with the markdown of the formatted
;; content when the plain content does not reproduce it.
(defun neoment-compose-test-edit-prefill (content formatted &optional attachment)
  "Return the edit prefill of a message with CONTENT and FORMATTED.
ATTACHMENT, when non-nil, is the message's and the edit's attachment."
  (let* ((msg (neoment-message--create :id "$m" :sender "@me:s"
                                       :content content
                                       :formatted-content formatted
                                       :attachment attachment))
         (buffer (neoment-compose-open
                  "!r:s" :relation (list :type 'replace :message msg)
                  :attachment attachment)))
    (unwind-protect (with-current-buffer buffer (buffer-string))
      (kill-buffer buffer))))

(ert-deftest neoment-compose-edit-prefill-formatted ()
  (neoment-compose-test
    (save-window-excursion
      ;; Formatting the body does not carry.
      (should (equal (neoment-compose-test-edit-prefill
                      "see docs" "see <strong>docs</strong>")
                     "see **docs**"))
      ;; A body whose own HTML is the formatted content stays as typed.
      (should (equal (neoment-compose-test-edit-prefill
                      "my_var here"
                      (car (neoment-compose--html-with-mentions "my_var here" "!r:s")))
                     "my_var here"))
      (should (equal (neoment-compose-test-edit-prefill
                      "hi @alice:s"
                      "hi <a href=\"https://matrix.to/#/@alice:s\">Alice</a>")
                     "hi @alice:s"))
      ;; No formatted content.
      (should (equal (neoment-compose-test-edit-prefill "hello" nil) "hello"))
      ;; Issue #230: empty lines are kept, also inside a code block.
      (should (equal (neoment-compose-test-edit-prefill "```\na\n\nb\n```" nil)
                     "```\na\n\nb\n```"))
      ;; Only the newlines at the edges are removed.
      (should (equal (neoment-compose-test-edit-prefill
                      "x" "<pre><code class=\"language-r\">x</code></pre>")
                     "```r\nx\n```"))
      ;; Paragraphs from another client keep their gap.
      (should (equal (neoment-compose-test-edit-prefill
                      "Hello!\n\nHow are you?"
                      "<p>Hello!</p><p>How <b>are</b> you?</p>")
                     "Hello!\n\nHow **are** you?"))
      ;; A mention pill becomes the user id.
      (should (equal (neoment-compose-test-edit-prefill
                      "hi Alice, see this"
                      "hi <a href=\"https://matrix.to/#/@alice:s\">Alice</a>, see <em>this</em>")
                     "hi @alice:s, see *this*"))
      ;; A pill with an old display name.
      (should (equal (neoment-compose-test-edit-prefill
                      "hi @alice:s"
                      "hi <a href=\"https://matrix.to/#/@alice:s\">Ally</a>")
                     "hi @alice:s"))
      ;; Other matrix.to links stay links.
      (should (equal (neoment-compose-test-edit-prefill
                      "go here now"
                      "go <a href=\"https://matrix.to/#/#room:s\">here</a> <b>now</b>")
                     "go [here](https://matrix.to/#/#room:s) **now**"))
      ;; The reply fallback is not prefilled.
      (should (equal (neoment-compose-test-edit-prefill
                      "> <@bob:s> hi\n\nhello"
                      "<mx-reply><blockquote>hi</blockquote></mx-reply><b>hello</b>")
                     "**hello**"))
      ;; Attachments: a formatted caption, and no caption.
      (let ((attachment '(:type image :url "mxc://s/a" :filename "a.png"
                                :mimetype "image/png")))
        (should (equal (neoment-compose-test-edit-prefill
                        "nice view" "<em>nice</em> view" attachment)
                       "*nice* view"))
        (should (equal (neoment-compose-test-edit-prefill
                        "a.png" "<em>a.png</em>" attachment)
                       ""))))))

(ert-deftest neoment-compose-edit-prefill-editable-markdown ()
  (neoment-compose-test
    (save-window-excursion
      ;; A blockquote becomes `> ' lines, which send as a blockquote.
      (let ((prefill (neoment-compose-test-edit-prefill
                      "> quoted\n\nanswer"
                      "<blockquote>quoted</blockquote><b>answer</b>")))
        (should (equal prefill "> quoted\n**answer**"))
        (should (equal (neoment-markdown-to-html prefill)
                       "<blockquote>quoted</blockquote><br /><strong>answer</strong>")))
      ;; A spoiler becomes the compose spoiler syntax.
      (let ((prefill (neoment-compose-test-edit-prefill
                      "see secret"
                      "see <span data-mx-spoiler=\"plot\">secret</span>")))
        (should (equal prefill "see >!secret<!"))
        (should (equal (neoment-markdown-to-html prefill)
                       "see <span data-mx-spoiler>secret</span>")))
      ;; A custom emoticon becomes its shortcode.
      (should (equal (neoment-compose-test-edit-prefill
                      ":party: done"
                      "<img data-mx-emoticon src=\"mxc://s/p\" alt=\":party:\" title=\":party:\"> <b>done</b>")
                     ":party: **done**")))))

;; A message sent by neoment still prefills its plain body after a
;; mentioned user renames: pills are compared by user id only.
(ert-deftest neoment-compose-edit-prefill-renamed-mention ()
  (neoment-compose-test
    (save-window-excursion
      (let* ((content "> quoted\nhi @alice:s")
             (formatted (car (neoment-compose--html-with-mentions content "!r:s"))))
        (should (string-match-p ">Alice</a>" formatted))
        (neoment-test-set-member-name "!r:s" "@alice:s" "Alicia")
        (should (equal (neoment-compose-test-edit-prefill content formatted)
                       content))
        ;; A user whose name is no longer known: no pill is sent now.
        (should (equal (neoment-compose-test-edit-prefill
                        "hi @zed:s"
                        "hi <a href=\"https://matrix.to/#/@zed:s\">Zed</a>")
                       "hi @zed:s"))
        ;; A pill whose user id differs is not the plain body.
        (should (equal (neoment-compose-test-edit-prefill
                        "hi @alice:s"
                        "hi <a href=\"https://matrix.to/#/@bob:s\">Alice</a>")
                       "hi @bob:s"))))))

(ert-deftest neoment-compose-edit-prefill-bracketed-pill ()
  (neoment-compose-test
    (save-window-excursion
      (should (equal (neoment-compose-test-edit-prefill
                      "hi [Discord] Carol"
                      "<b>hi</b> <a href=\"https://matrix.to/#/@carol:s\">[Discord] Carol</a>")
                     "**hi** @carol:s")))))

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

(ert-deftest neoment-compose-send-clears-read-hold ()
  (neoment-compose-test
    (puthash "main" '(1000 . "$2") (neoment-room-read-holds room))
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "nope")))
      (neoment-compose-send "!r:s" "x"))
    (should (equal (gethash "main" (neoment-room-read-holds room)) '(1000 . "$2")))
    ;; Thread replies and edits keep the room's hold.
    (neoment-compose-send "!r:s" "x" :thread-root-id "$root")
    (should (equal (gethash "main" (neoment-room-read-holds room)) '(1000 . "$2")))
    (neoment-compose-send "!r:s" "x" :replace "$old")
    (should (equal (gethash "main" (neoment-room-read-holds room)) '(1000 . "$2")))
    ;; A plain main timeline message clears it.
    (neoment-compose-send "!r:s" "x")
    (should-not (gethash "main" (neoment-room-read-holds room)))))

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
    (should (neoment-test-message-p "Message to dev not sent: nope"))))

;;;; 6.4 Mentions

(defmacro neoment-compose-test-mentions (members &rest body)
  "Run BODY in a compose buffer of room `!r:s' whose other members are MEMBERS.
MEMBERS is a list of (ID . NAME), where a nil NAME means no known name."
  (declare (indent 1))
  `(neoment-compose-test
     (clrhash (neoment-room-members room))
     (clrhash (neoment-room-member-names room))
     (puthash "@me:s" t (neoment-room-members room))
     (dolist (m ,members)
       (puthash (car m) t (neoment-room-members room))
       (when (cdr m)
         (neoment-test-set-member-name "!r:s" (car m) (cdr m))))
     (with-temp-buffer
       (neoment-compose-mode)
       (setq neoment--room-id "!r:s")
       ,@body)))

(defconst neoment-compose-test-smiths
  '(("@jane:s" . "Jane Smith") ("@john:s" . "John Smith") ("@bob:s"))
  "Members with a shared word in their names and one without a name.")

(defun neoment-compose-test-mention-all (text)
  "Return the mention candidates offered for TEXT, as the style finds them."
  (let* ((table (neoment-compose--mention-table))
         (all (completion-all-completions text table nil (length text))))
    (sort (mapcar #'substring-no-properties (take (safe-length all) all))
          #'string<)))

(defun neoment-compose-test-mention-choose (candidate)
  "Choose CANDIDATE of the mention completion at point, as a completion UI does."
  (let* ((capf (neoment-compose-mention-capf))
         (exit (plist-get (nthcdr 3 capf) :exit-function)))
    (should (member candidate
                    (mapcar #'substring-no-properties
                            (all-completions "" (nth 2 capf)))))
    (delete-region (nth 0 capf) (nth 1 capf))
    (goto-char (nth 0 capf))
    (insert candidate)
    (funcall exit candidate 'finished)))

(defun neoment-compose-test-category (table)
  "Return the completion category of TABLE."
  (completion-metadata-get (completion-metadata "" table nil) 'category))

(ert-deftest neoment-compose-mention-candidates ()
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (let ((candidates (neoment-compose--mention-candidates)))
      (should (equal candidates '("jane:s Jane Smith" "john:s John Smith" "bob:s")))
      ;; The name is dimmed, the id is not.
      (should (eq (get-text-property 7 'face (car candidates)) 'completions-annotations))
      (should-not (get-text-property 0 'face (car candidates))))))

(ert-deftest neoment-compose-mention-table-narrows ()
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @smith")
    (let ((table (nth 2 (neoment-compose-mention-capf))))
      (should (equal (neoment-compose-test-category table) 'neoment-user))
      ;; A UI that keeps the table queries it again with another string.
      (should (equal (all-completions "jo" table) '("john:s John Smith")))
      ;; It behaves like a plain list.
      (dolist (string '("" "j" "ja" "jane:s Jane Smith" "x" "bob:s"))
        (should (equal (try-completion string table)
                       (try-completion string (neoment-compose--mention-candidates))))))))

(ert-deftest neoment-compose-mention-style ()
  (neoment-compose-test-mentions
      (append neoment-compose-test-smiths '(("@janet:s" . "Janet Doe")))
    (let ((table (neoment-compose--mention-table)))
      ;; Several matches by name: the text is kept.
      (should (equal (completion-try-completion "smith" table nil 5) '("smith" . 5)))
      (should (equal (neoment-compose-test-mention-all "smith")
                     '("jane:s Jane Smith" "john:s John Smith")))
      ;; Several matches that start with the text: their common prefix.
      (should (equal (completion-try-completion "jan" table nil 3) '("jane" . 4)))
      ;; A sole match.
      (should (equal (completion-try-completion "doe" table nil 3)
                     '("janet:s Janet Doe" . 17)))
      (should (eq (completion-try-completion "bob:s" table nil 5) t))
      (should-not (completion-try-completion "zed" table nil 3))
      ;; Case is ignored.
      (should (equal (neoment-compose-test-mention-all "SMITH")
                     '("jane:s Jane Smith" "john:s John Smith")))
      (should (equal (completion-try-completion "DOE" table nil 3)
                     '("janet:s Janet Doe" . 17)))))
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (should (equal (completion-try-completion "ja" (neoment-compose--mention-table) nil 2)
                   '("jane:s Jane Smith" . 17)))))

(ert-deftest neoment-compose-mention-style-respects-case ()
  "Without `completion-ignore-case', the common prefix is matched with case."
  (neoment-compose-test-mentions
      '(("@jane:s" . "Jane Smith") ("@janet:s" . "Janet Doe"))
    (setq-local completion-ignore-case nil)
    (let ((table (neoment-compose--mention-table)))
      ;; Both names contain `Jan' but no id starts with it: the text stays.
      (should (equal (neoment-compose-test-mention-all "Jan")
                     '("jane:s Jane Smith" "janet:s Janet Doe")))
      (should (equal (completion-try-completion "Jan" table nil 3) '("Jan" . 3)))
      (should (equal (completion-try-completion "jan" table nil 3) '("jane" . 4))))))

(ert-deftest neoment-compose-mention-name-flattened ()
  "Control characters and whitespace runs in a name become single spaces."
  (neoment-compose-test-mentions
      '(("@x:s" . "Evil\nName") ("@y:s" . " Tab\t\t Bell\a ") ("@z:s" . "\n"))
    (should (equal (mapcar #'substring-no-properties (neoment-compose--mention-candidates))
                   '("x:s Evil Name" "y:s Tab Bell" "z:s")))
    (insert "hi @evil")
    (neoment-compose-test-mention-choose "x:s Evil Name")
    (should (equal (buffer-string) "hi @x:s"))))

(ert-deftest neoment-compose-mention-exit-no-op ()
  "The exit function leaves the buffer alone when `@candidate' is not before point."
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @jane")
    (let ((exit (plist-get (nthcdr 3 (neoment-compose-mention-capf)) :exit-function)))
      (insert " other")
      (funcall exit "jane:s Jane Smith" 'finished)
      (should (equal (buffer-string) "hi @jane other"))
      ;; Not a finished status.
      (erase-buffer)
      (insert "hi @jane:s Jane Smith")
      (funcall exit "jane:s Jane Smith" 'unknown)
      (should (equal (buffer-string) "hi @jane:s Jane Smith")))))

(ert-deftest neoment-compose-mention-not-exclusive-without-match ()
  "Other completion functions run when no member matches."
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @zed")
    (should (eq (plist-get (nthcdr 3 (neoment-compose-mention-capf)) :exclusive) 'no))))

(ert-deftest neoment-compose-mention-keeps-text ()
  "Several members match by name: the typed text stays (#140)."
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @smith")
    (let ((completion-auto-help t))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer (current-buffer))
            (when (get-buffer "*Completions*")
              (kill-buffer "*Completions*"))
            (completion-at-point)
            (should (get-buffer-window "*Completions*"))
            ;; The default UI lists both members, with `@' and their names.
            (with-current-buffer "*Completions*"
              (should (string-match-p "@jane:s Jane Smith" (buffer-string)))
              (should (string-match-p "@john:s John Smith" (buffer-string)))
              (should-not (string-match-p "bob" (buffer-string)))))
        (when (get-buffer "*Completions*")
          (kill-buffer "*Completions*"))))
    (should (equal (buffer-string) "hi @smith"))
    (should (equal (neoment-compose-test-mention-all "smith")
                   '("jane:s Jane Smith" "john:s John Smith")))))

(ert-deftest neoment-compose-mention-sole-match ()
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @ja")
    (completion-at-point)
    (should (equal (buffer-string) "hi @jane:s"))
    (should-not (text-properties-at 4))
    (should (= (point) (point-max)))
    ;; A member without a name.
    (insert " @bo")
    (should (equal (neoment-compose-test-mention-all "bo") '("bob:s")))
    (completion-at-point)
    (should (equal (buffer-string) "hi @jane:s @bob:s"))))

(ert-deftest neoment-compose-mention-choose ()
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @jane")
    (neoment-compose-test-mention-choose "jane:s Jane Smith")
    (should (equal (buffer-string) "hi @jane:s"))
    (should-not (next-single-property-change (point-min) 'face))))

(ert-deftest neoment-compose-mention-point-inside ()
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "hi @jane there")
    (goto-char 7)
    (let ((capf (neoment-compose-mention-capf)))
      (should (equal (list (nth 0 capf) (nth 1 capf)) '(5 9))))
    (completion-at-point)
    (should (equal (buffer-string) "hi @jane:s there"))))

(ert-deftest neoment-compose-mention-affixation ()
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "@")
    (let* ((capf (neoment-compose-mention-capf))
           (affix (plist-get (nthcdr 3 capf) :affixation-function)))
      (should-not (plist-get (nthcdr 3 capf) :annotation-function))
      ;; Exclusive when a member matches, so that a match by name is not
      ;; skipped for having no prefix match.
      (should (eq (plist-get (nthcdr 3 capf) :exclusive) t))
      (should (equal (funcall affix '("jane:s Jane Smith" "bob:s"))
                     '(("jane:s Jane Smith" "@" "") ("bob:s" "@" "")))))))

(ert-deftest neoment-compose-mention-completion ()
  (neoment-compose-test
    (with-temp-buffer
      (neoment-compose-mode)
      (setq neoment--room-id "!r:s")
      (insert "hi @ali")
      (let ((capf (neoment-compose-mention-capf)))
        (should (= (nth 0 capf) 5))
        (should (equal (neoment-compose-test-mention-all "ali") '("alice:s Alice"))))
      (insert "\n@B")
      (should (equal (neoment-compose-test-mention-all "B") '("bob:s Bob")))
      (insert " @")
      ;; Every member except the user.
      (should (equal (neoment-compose-test-mention-all "")
                     '("alice:s Alice" "bob:s Bob"))))))

(ert-deftest neoment-compose-mention-not-inside-word ()
  "An `@' inside a word, URL or after another `@' starts no completion (#141)."
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (dolist (text '("foo@ja" "mail jo.doe@ja" "https://example.org/@ja" "@@ja"))
      (erase-buffer)
      (insert text)
      (should-not (neoment-compose-mention-capf)))
    (erase-buffer)
    (insert "foo@ja")
    ;; In place of the other functions, such as ispell's, whose answers
    ;; depend on the system.
    (setq-local completion-at-point-functions
                (list #'neoment-compose-mention-capf
                      #'neoment-compose-emoji-capf))
    (unwind-protect
        (save-window-excursion
          (switch-to-buffer (current-buffer))
          (completion-at-point)
          (should (equal (buffer-string) "foo@ja")))
      (when (get-buffer "*Completions*")
        (kill-buffer "*Completions*")))))

(ert-deftest neoment-compose-mention-start-allowed ()
  "An `@' at line start or after whitespace or an opener starts completion."
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (dolist (prefix '("" "hi " "hi\n" "ask (" "ask [" "ask {" "ask \"" "ask '"))
      (erase-buffer)
      (insert prefix "@ja")
      (should (= (nth 0 (neoment-compose-mention-capf)) (+ (length prefix) 2)))
      (completion-at-point)
      (should (equal (buffer-string) (concat prefix "@jane:s"))))))

(ert-deftest neoment-compose-mention-inside-opener-extent ()
  "With point inside a mention after an opener, the capf covers just the name."
  (neoment-compose-test-mentions neoment-compose-test-smiths
    (insert "ask (@jane there")
    ;; Point inside `jane': "ask (@" is 6 characters, so `jane' is 7-11.
    (goto-char 9)
    (let ((capf (neoment-compose-mention-capf)))
      (should (= (nth 0 capf) 7))
      (should (= (nth 1 capf) 11))
      (should (equal (buffer-substring (nth 0 capf) (nth 1 capf)) "jane")))))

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
      ;; Exclusive when an emoji matches, so that a word inside the name
      ;; is not skipped for having no prefix match.
      (should (eq (plist-get props :exclusive) t))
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

(defun neoment-compose-test-other-capf ()
  "Complete the word before point from a fixed list, as ispell does.
It is not exclusive, and its words start like the emoji names typed in
the tests, so it answers whenever emoji completion is skipped."
  (let ((end (point))
        (start (save-excursion (skip-chars-backward "a-z_") (point))))
    (when (< start end)
      (list start end '("zzqxword" "tears_offline" "of_joyful" "exhale")
            :exclusive 'no))))

(defmacro neoment-compose-test-with-other-capf (&rest body)
  "Run BODY in a compose buffer with another completion function after emoji's.
BODY runs once under each of the `completion-styles' lists of
`neoment-compose-emoji-completion-at-point'."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'minibuffer-message) #'ignore))
     (dolist (styles '((basic partial-completion emacs22) (substring) (basic)
                       (partial-completion) (flex)))
       (let ((completion-styles styles))
         (with-temp-buffer
           (neoment-compose-mode)
           ;; In place of the other functions, such as ispell's, whose
           ;; answers depend on the system.
           (setq-local completion-at-point-functions
                       (list #'neoment-compose-emoji-capf
                             #'neoment-compose-mention-capf
                             #'neoment-compose-test-other-capf))
           ,@body)))))

(ert-deftest neoment-compose-emoji-not-exclusive-without-match ()
  "Other completion functions run when no emoji matches."
  (with-temp-buffer
    (neoment-compose-mode)
    (insert "lol :zzqx")
    (should (eq (plist-get (nthcdr 3 (neoment-compose-emoji-capf)) :exclusive) 'no))))

(ert-deftest neoment-compose-emoji-category-style ()
  "The emoji category uses the `neoment-mention' style by default."
  (with-temp-buffer
    (neoment-compose-mode)
    (insert "lol :joy")
    (should (eq (neoment-compose-test-category (nth 2 (neoment-compose-emoji-capf)))
                'neoment-emoji))
    (should (equal (assq 'neoment-emoji completion-category-defaults)
                   '(neoment-emoji (styles neoment-mention))))))

(ert-deftest neoment-compose-emoji-keeps-text-with-other-capf ()
  "Several emoji match inside their name: the typed text stays (#142)."
  (neoment-compose-test-with-other-capf
    (insert "lol :tears_of")
    (let ((completion-auto-help t))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer (current-buffer))
            ;; Stale content from another style must not pass the test.
            (when (get-buffer "*Completions*")
              (kill-buffer "*Completions*"))
            (completion-at-point)
            (should (get-buffer-window "*Completions*"))
            (with-current-buffer "*Completions*"
              (should (string-match-p "face_with_tears_of_joy" (buffer-string)))
              (should (string-match-p "cat_with_tears_of_joy" (buffer-string)))
              (should-not (string-match-p "tears_offline" (buffer-string)))))
        (when (get-buffer "*Completions*")
          (kill-buffer "*Completions*"))))
    (should (equal (buffer-string) "lol :tears_of"))
    (erase-buffer)
    (insert "x :of_joy")
    (completion-at-point)
    (should (equal (buffer-string) "x :of_joy"))))

(ert-deftest neoment-compose-emoji-sole-match-with-other-capf ()
  "A sole emoji matched inside its name is inserted (#142)."
  (neoment-compose-test-with-other-capf
    (insert "hi :exhal")
    (completion-at-point)
    (should (equal (buffer-string) (concat "hi " (string #x1F62E #x200D #x1F4A8))))))

(ert-deftest neoment-compose-emoji-no-match-with-other-capf ()
  "Without an emoji match, the next completion function answers."
  (neoment-compose-test-with-other-capf
    (insert "lol :zzqx")
    (completion-at-point)
    (should (equal (buffer-string) "lol :zzqxword"))))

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
      (should (equal (neoment-compose-test-mention-all "all") '("alice:s Ally")))
      ;; Shown with the room's name.
      (should (eq (get-text-property 8 'face
                                     (car (all-completions "" (nth 2 (neoment-compose-mention-capf)))))
                  'completions-annotations)))))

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

(defun neoment-compose-test-bob-link (name)
  "Return the link to @bob:s with NAME."
  (format "<a href=\"https://matrix.to/#/@bob:s\">%s</a>" name))

(ert-deftest neoment-compose-mention-before-punctuation ()
  ;; Punctuation after a mention is not part of the id (#120).
  (neoment-compose-test
    (dolist (punctuation '("," "." "!" "?" ")" ":" ";"))
      (let ((c (neoment-compose-message-content
                (format "hi @bob:s%s there" punctuation) :room-id "!r:s")))
        (should (equal (alist-get 'formatted_body c)
                       (format "hi %s%s there" (neoment-compose-test-bob-link "Bob")
                               punctuation)))
        (should (equal (alist-get 'm.mentions c) '((user_ids . ["@bob:s"]))))))))

(ert-deftest neoment-compose-mention-server-dots-and-port ()
  (neoment-compose-test
    (neoment-test-set-member-name "!r:s" "@bob:matrix.org" "Bob")
    (neoment-test-set-member-name "!r:s" "@carol:host:8448" "Carol")
    (let ((c (neoment-compose-message-content
              "ask @bob:matrix.org. or @carol:host:8448!" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c)
                     (concat "ask <a href=\"https://matrix.to/#/@bob:matrix.org\">Bob</a>."
                             " or <a href=\"https://matrix.to/#/@carol:host:8448\">Carol</a>!")))
      (should (equal (alist-get 'm.mentions c)
                     '((user_ids . ["@bob:matrix.org" "@carol:host:8448"])))))))

(ert-deftest neoment-compose-mention-localpart-with-dots ()
  (neoment-compose-test
    (neoment-test-set-member-name "!r:s" "@first.last:s" "First")
    (let ((c (neoment-compose-message-content "hi @first.last:s, there" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c)
                     "hi <a href=\"https://matrix.to/#/@first.last:s\">First</a>, there"))
      (should (equal (alist-get 'm.mentions c) '((user_ids . ["@first.last:s"])))))))

(ert-deftest neoment-compose-mention-end-of-line ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content "hi @bob:s\nthere" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c)
                     (format "hi %s<br />there" (neoment-compose-test-bob-link "Bob")))))))

(ert-deftest neoment-compose-mention-not-in-code ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content "run `@bob:s`" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c) "run <code>@bob:s</code>"))
      (should-not (alist-get 'm.mentions c)))))

(ert-deftest neoment-compose-mention-not-in-link ()
  (neoment-compose-test
    (let ((c (neoment-compose-message-content
              "[profile](https://matrix.to/#/@bob:s)" :room-id "!r:s")))
      (should (equal (alist-get 'formatted_body c)
                     "<a href=\"https://matrix.to/#/@bob:s\">profile</a>"))
      (should-not (alist-get 'm.mentions c)))))

(ert-deftest neoment-compose-unnamed-mentions-before-punctuation ()
  (should-not (neoment-compose--unnamed-mentions
               (neoment-message--create :id "$m" :sender "@me:s"
                                        :content "thanks @bob:s." :mentions '("@bob:s")))))

(ert-deftest neoment-compose-unnamed-mentions-in-code-or-link ()
  ;; An id only inside code or a link is not named, so the stored
  ;; mention is kept.
  (should (equal (neoment-compose--unnamed-mentions
                  (neoment-message--create :id "$m" :sender "@me:s"
                                           :content "see `@bob:s`" :mentions '("@bob:s")))
                 '("@bob:s")))
  (should (equal (neoment-compose--unnamed-mentions
                  (neoment-message--create
                   :id "$m" :sender "@me:s"
                   :content "[x](https://matrix.to/#/@bob:s) @al:s"
                   :mentions '("@bob:s" "@al:s")))
                 '("@bob:s"))))

(ert-deftest neoment-compose-unnamed-mentions-from-edit-text ()
  ;; The plain body names no one, the edit text names the pill's user.
  (neoment-compose-test
    (should-not (neoment-compose--unnamed-mentions
                 (neoment-message--create
                  :id "$m" :sender "@me:s" :content "hi Bob"
                  :formatted-content "hi <a href=\"https://matrix.to/#/@bob:s\">Bob</a>"
                  :mentions '("@bob:s"))
                 "!r:s"))
    (should (equal (neoment-compose--unnamed-mentions
                    (neoment-message--create
                     :id "$m" :sender "@me:s" :content "hi @bob:s"
                     :formatted-content "<b>hi</b>"
                     :mentions '("@bob:s"))
                    "!r:s")
                   '("@bob:s")))))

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
      (should-not (assq 'info new))
      (neoment-compose-test-should-be-text-fallback c)
      (should-not (string-search ":null" (neoment-json-encode c))))))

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
      (should-not (assq 'info c))
      (should-not (string-search "{}" (neoment-json-encode c))))))

;;;; Unknown attachment info is left out (issue #132)

(ert-deftest neoment-compose-attachment-info-unknown-size ()
  "An unknown or malformed size is left out of `info'."
  (neoment-compose-test
    (dolist (size '(nil "5" -1 1.5))
      (let* ((c (neoment-compose-message-content
                 "cap" :attachment `(:filename "r.pdf" :url "mxc://s/f"
                                               :mimetype "application/pdf" :size ,size)))
             (json (neoment-json-encode c)))
        (should (equal (alist-get 'info c) '((mimetype . "application/pdf"))))
        (should-not (string-search "\"size\"" json))
        (should-not (string-search ":null" json))))))

(ert-deftest neoment-compose-attachment-info-unknown-mimetype ()
  "An unknown or non-string mimetype is left out of `info'."
  (neoment-compose-test
    (dolist (mimetype '(nil 3))
      (let* ((c (neoment-compose-message-content
                 "cap" :attachment `(:filename "r.bin" :url "mxc://s/f"
                                               :mimetype ,mimetype :size 10)))
             (json (neoment-json-encode c)))
        (should (equal (alist-get 'info c) '((size . 10))))
        (should-not (string-search "\"mimetype\"" json))
        (should-not (string-search ":null" json))))))

(ert-deftest neoment-compose-attachment-info-none-known ()
  "An attachment with only an mxc url has no `info' key."
  (neoment-compose-test
    (let* ((c (neoment-compose-message-content
               "cap" :attachment '(:url "mxc://s/f")))
           (json (neoment-json-encode c)))
      (should (equal (alist-get 'url c) "mxc://s/f"))
      (should-not (assq 'info c))
      (should-not (string-search ":null" json))
      (should-not (string-search "{}" json)))))

(ert-deftest neoment-compose-attachment-encrypted ()
  (neoment-compose-test
    (let ((attachment `( :filename "a.png" :url "mxc://s/a" :mimetype "image/png" :size 7
                         :encryption ,neoment-test-encryption
                         :thumbnail (:mxc-url "mxc://s/t" :width 1
                                              :encryption ,neoment-test-encryption))))
      (cl-flet ((content (body &rest args)
                  (neoment-json-decode
                   (neoment-json-encode
                    (apply #'neoment-compose-message-content body
                           :attachment attachment args)))))
        (let ((new (content "" :thread-root-id "$root")))
          (should (equal (alist-get 'body new) "a.png"))
          (should (equal (alist-get 'msgtype new) "m.image"))
          (should (equal (alist-get 'file new) (neoment-test-file "mxc://s/a")))
          (should-not (assq 'url new))
          (should (equal (alist-get 'info new)
                         `((mimetype . "image/png") (size . 7)
                           (thumbnail_file . ,(neoment-test-file "mxc://s/t"))
                           (thumbnail_info . ((w . 1))))))
          (should (equal (neoment-json-get new 'm.relates_to 'event_id) "$root"))
          (let ((read (neoment-events--content-attachment new 'image)))
            (should (equal (plist-get read :mxc-url) "mxc://s/a"))
            (should (equal (plist-get read :encryption) neoment-test-encryption))
            (should (equal (plist-get (plist-get read :thumbnail) :encryption)
                           neoment-test-encryption))))
        (let* ((edit (content "new" :replace "$1"))
               (new (alist-get 'm.new_content edit)))
          (should (equal (alist-get 'body new) "new"))
          (should (equal (alist-get 'file new) (neoment-test-file "mxc://s/a")))
          (should-not (assq 'url new))
          (dolist (key '(file url info filename))
            (should-not (assq key edit))))))))

(ert-deftest neoment-compose-attachment-info-thumbnail-only ()
  "An attachment whose only known info is an mxc thumbnail."
  (neoment-compose-test
    (let* ((c (neoment-compose-message-content
               "cap" :attachment '(:url "mxc://s/f"
                                        :thumbnail (:mxc-url "mxc://s/t" :width 3))))
           (info (alist-get 'info c))
           (json (neoment-json-encode c)))
      (should (equal (alist-get 'thumbnail_url info) "mxc://s/t"))
      (should (equal (alist-get 'thumbnail_info info) '((w . 3))))
      (should-not (assq 'mimetype info))
      (should-not (assq 'size info))
      (should-not (string-search ":null" json)))))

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

;;;; Edit msgtype (issue #148)

(defun neoment-compose-test-edit-msgtype (msgtype text &optional attachment)
  "Return the content of an edit of $m to TEXT, of recorded MSGTYPE.
ATTACHMENT, when non-nil, is sent with the edit."
  (neoment-compose-message-content text :replace "$m" :msgtype msgtype
                                   :attachment attachment))

(ert-deftest neoment-compose-edit-emote-keeps-msgtype ()
  (neoment-compose-test
    (let* ((c (neoment-compose-test-edit-msgtype "m.emote" "waves"))
           (new (alist-get 'm.new_content c)))
      (should (equal (alist-get 'msgtype c) "m.emote"))
      (should (equal (alist-get 'msgtype new) "m.emote"))
      (should (equal (alist-get 'body c) "* waves"))
      (should (equal (alist-get 'body new) "waves")))))

(ert-deftest neoment-compose-edit-notice-keeps-msgtype ()
  (neoment-compose-test
    (let ((c (neoment-compose-test-edit-msgtype "m.notice" "build passed")))
      (should (equal (alist-get 'msgtype c) "m.notice"))
      (should (equal (alist-get 'msgtype (alist-get 'm.new_content c)) "m.notice")))))

(ert-deftest neoment-compose-edit-other-msgtype-is-text ()
  (neoment-compose-test
    (dolist (msgtype '("m.text" "org.example.custom" nil))
      (let ((c (neoment-compose-test-edit-msgtype msgtype "fixed")))
        (should (equal (alist-get 'msgtype c) "m.text"))
        (should (equal (alist-get 'msgtype (alist-get 'm.new_content c)) "m.text"))))))

(ert-deftest neoment-compose-edit-attachment-msgtype-wins ()
  (neoment-compose-test
    (let ((c (neoment-compose-test-edit-msgtype
              "m.notice" "new caption"
              '(:filename "a.png" :url "mxc://s/a" :mimetype "image/png" :size 5))))
      (should (equal (alist-get 'msgtype (alist-get 'm.new_content c)) "m.image"))
      (neoment-compose-test-should-be-text-fallback c))))

;; Only an edit takes the msgtype of the message it acts on.
(ert-deftest neoment-compose-reply-to-emote-is-text ()
  (neoment-compose-test
    (let ((c (neoment-compose-test-send
              "ok" :relation (list :type 'reply
                                   :message (neoment-message--create
                                             :id "$e" :sender "@bob:s"
                                             :content "waves" :msgtype "m.emote")))))
      (should (equal (alist-get 'msgtype c) "m.text")))))

;; `neoment-compose-send-and-close' passes the edited message's msgtype.
(ert-deftest neoment-compose-send-and-close-edit-keeps-emote ()
  (neoment-compose-test
    (save-window-excursion
      (with-current-buffer
          (neoment-compose-open
           "!r:s" :relation
           (list :type 'replace
                 :message (neoment-message--create :id "$m" :sender "@me:s"
                                                   :content "waves"
                                                   :msgtype "m.emote")))
        (erase-buffer)
        (insert "waves back")
        (neoment-compose-send-and-close)))
    (let ((c (plist-get (car neoment-test--requests) :json)))
      (should (equal (alist-get 'msgtype c) "m.emote"))
      (should (equal (alist-get 'msgtype (alist-get 'm.new_content c)) "m.emote")))))

;; Issue #230: an edit sent unchanged keeps the message's empty lines.
(ert-deftest neoment-compose-send-unchanged-edit-keeps-empty-lines ()
  (dolist (formatted '(nil "<p>Hello!</p><p>How are you?</p>"))
    (neoment-compose-test
      (save-window-excursion
        (with-current-buffer
            (neoment-compose-open
             "!r:s" :relation
             (list :type 'replace
                   :message (neoment-message--create
                             :id "$m" :sender "@me:s"
                             :content "Hello!\n\nHow are you?"
                             :formatted-content formatted)))
          (should (equal (buffer-string) "Hello!\n\nHow are you?"))
          (neoment-compose-send-and-close)))
      (let ((c (plist-get (car neoment-test--requests) :json)))
        (should (equal (alist-get 'body (alist-get 'm.new_content c))
                       "Hello!\n\nHow are you?"))))))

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

;; The reply's cached quote is still a placeholder, but the room stores
;; the replied message: the edit treats it as loaded.
(ert-deftest neoment-compose-edit-reply-to-loaded-message ()
  (neoment-compose-test
    (puthash "$orig" (neoment-message--create :id "$orig" :sender "@bob:s" :content "q")
             (neoment-room-messages room))
    (neoment-compose-test-should-mentions
     (neoment-compose-test-edit (neoment-compose-test-placeholder)
                                '("@bob:s" "@carol:s") "fixed" "ok")
     [] ["@bob:s"])))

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
      (neoment-compose-test--kill-buffers)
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
                 (lambda (_room-id _type content callback &optional _txn-id)
                   (setq sent content)
                   (funcall callback '(:ok "$sent")))))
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

;;;; Failed edits (issue #326)

(defconst neoment-compose-test-network-error
  '(:error (:status nil :error "Network error"))
  "The result of a request that got no answer.")

(defmacro neoment-compose-sending-test (&rest body)
  "Run BODY as `neoment-compose-test', with every request left unanswered.
`room-window' is the only window at the start.  Remaining compose
buffers are killed at the end."
  (declare (indent 0))
  `(neoment-compose-test
     (neoment-test-with-http (lambda (_) 'pending)
       (save-window-excursion
         (delete-other-windows)
         (let ((room-window (selected-window)))
           (ignore room-window)
           (unwind-protect (progn ,@body)
             (neoment-compose-test--kill-buffers)))))))

(defun neoment-compose-test--kill-buffers ()
  "Kill every compose buffer."
  (dolist (buffer (buffer-list))
    (when (eq (buffer-local-value 'major-mode buffer) 'neoment-compose-mode)
      (kill-buffer buffer))))

(defun neoment-compose-test--answer (result)
  "Answer the last request with RESULT."
  (funcall (plist-get (car (last neoment-test--requests)) :callback) result))

(defun neoment-compose-test--start (text &rest open-args)
  "Send TEXT from a compose buffer opened with OPEN-ARGS; return the buffer."
  (let ((buffer (apply #'neoment-compose-open "!r:s" open-args)))
    (with-current-buffer buffer
      (insert text)
      (neoment-compose-send-and-close))
    buffer))

(defun neoment-compose-test--start-edit (text &rest open-args)
  "Send TEXT as an edit from a compose buffer opened with OPEN-ARGS.
Return the buffer."
  (apply #'neoment-compose-test--start text
         :relation (list :type 'replace
                         :message (neoment-message--create :id "$m" :sender "@me:s"
                                                           :content ""))
         open-args))

(defun neoment-compose-test--should-be-editable (buffer text)
  "Check that BUFFER is open and editable, holds TEXT and is not sending."
  (should (buffer-live-p buffer))
  (with-current-buffer buffer
    (should (equal (buffer-string) text))
    (should-not buffer-read-only)
    (should-not mode-line-process)
    (should-not (window-dedicated-p (get-buffer-window buffer)))
    (should-not neoment-compose--sending)))

(ert-deftest neoment-api-send-event-request ()
  (neoment-compose-test
    (neoment-api-send-event "!r:s" "m.reaction" nil #'ignore)
    (neoment-api-send-event "!r:s" "m.reaction" nil #'ignore "txn1")
    (pcase-let ((`(,default ,given) (neoment-test-request-urls)))
      (should (string-match-p "/send/m.reaction/neoment-el-[0-9a-f-]+\\'" default))
      (should (string-suffix-p "/send/m.reaction/txn1" given)))
    (dolist (request neoment-test--requests)
      (should (equal (plist-get request :timeout) 60)))))

(ert-deftest neoment-compose-send-attempt ()
  (neoment-compose-test
    (let ((attempt (cons nil nil)))
      (neoment-compose-send "!r:s" "a" :replace "$m" :attempt attempt)
      (neoment-compose-send "!r:s" "a" :replace "$m" :attempt attempt)
      (neoment-compose-send "!r:s" "b" :replace "$m" :attempt attempt)
      (neoment-compose-send "!r:s" "b" :replace "$m")
      (neoment-compose-send "!r:s" "b" :replace "$m"))
    (pcase-let ((`(,first ,same . ,others) (neoment-test-request-urls)))
      (should (equal first same))
      (should (= (length others) 3))
      (should (= (length (seq-uniq (cons first others))) 4)))))

(ert-deftest neoment-compose-send-error-with-callback ()
  (neoment-compose-test
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "nope")))
      (let (result)
        (neoment-compose-send "!r:s" "x" :replace "$m"
                              :callback (lambda (r _) (setq result r)))
        (should (plist-get result :error))
        (should-not neoment-test--messages)
        (neoment-compose-send "!r:s" "x" :replace "$m")
        (should (neoment-test-message-p "Error sending message: nope"))))))

(ert-deftest neoment-compose-close-only-window ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-open "!r:s")))
      (delete-other-windows)
      (neoment-compose-cancel)
      (should-not (buffer-live-p buffer))
      (should (one-window-p)))))

(ert-deftest neoment-compose-sending-waits ()
  (neoment-compose-sending-test
    (let* ((height (window-height room-window))
           (buffer (neoment-compose-test--start-edit "hello")))
      (should (eq (selected-window) room-window))
      (should (get-buffer-window buffer))
      (with-current-buffer buffer
        (should (equal (buffer-string) "hello"))
        (should buffer-read-only)
        (should (equal mode-line-process " Sending...")))
      (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
      (should-not (buffer-live-p buffer))
      (should (eq (selected-window) room-window))
      (should (= (window-height room-window) height))
      (should-not neoment-test--messages))))

(ert-deftest neoment-compose-sent-keeps-other-window-selected ()
  (neoment-compose-sending-test
    (split-window-right)
    (dolist (other (list (next-window) (minibuffer-window)))
      (select-window room-window)
      (let ((buffer (neoment-compose-test--start-edit "hello")))
        (select-window other)
        (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
        (should-not (buffer-live-p buffer))
        (should (= (length (window-list nil 'no-minibuffer)) 2))
        (should (eq (selected-window) other))))))

(ert-deftest neoment-compose-sent-window-not-restored ()
  ;; As when the user leaves the minibuffer after the message was sent.
  (neoment-compose-sending-test
    (neoment-compose-test--start-edit "hello")
    (let ((configuration (current-window-configuration)))
      (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
      (set-window-configuration configuration)
      (should (one-window-p)))))

;; The windows of other frames need a terminal, which batch mode lacks.
(ert-deftest neoment-compose-sent-window-not-deletable ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-test--start-edit "hello"))
          (dedicated 'not-killed))
      (delete-other-windows (get-buffer-window buffer))
      (with-current-buffer buffer
        (add-hook 'kill-buffer-hook
                  (lambda ()
                    (setq dedicated (window-dedicated-p (get-buffer-window buffer))))
                  nil t))
      (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
      (should-not (buffer-live-p buffer))
      (should-not dedicated)
      (should (one-window-p)))))

(ert-deftest neoment-compose-failed-window-restored ()
  ;; As when the user leaves the minibuffer after the send failed.
  (neoment-compose-sending-test
    (let* ((buffer (neoment-compose-test--start-edit "hello"))
           (configuration (current-window-configuration)))
      (neoment-compose-test--answer neoment-compose-test-network-error)
      (set-window-configuration configuration)
      ;; Redisplay does this, but not in batch mode.
      (run-window-configuration-change-hook)
      (neoment-compose-test--should-be-editable buffer "hello"))))

(ert-deftest neoment-compose-failed-send-two-windows ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-test--start-edit "hello"))
          (other (split-window-right)))
      (set-window-buffer other buffer)
      (run-window-configuration-change-hook)
      (should (window-dedicated-p other))
      (neoment-compose-test--answer neoment-compose-test-network-error)
      (should (= (length (get-buffer-window-list buffer)) 2))
      (should-not (seq-some #'window-dedicated-p (get-buffer-window-list buffer))))))

(ert-deftest neoment-compose-late-success-keeps-cleared-buffer ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-test--start-edit "hello")))
      (neoment-compose--clear-sending)
      (with-current-buffer buffer (insert " all"))
      (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
      (neoment-compose-test--should-be-editable buffer "hello all"))))

(ert-deftest neoment-compose-failed-send-keeps-text ()
  (neoment-compose-sending-test
    (let* ((other (split-window-right))
           (buffer (neoment-compose-test--start-edit "hello")))
      (select-window other)
      (neoment-compose-test--answer neoment-compose-test-network-error)
      (should (equal neoment-test--messages
                     '("[Neoment] Error sending message: Network error")))
      (should (eq (selected-window) other))
      (should (get-buffer-window buffer))
      (neoment-compose-test--should-be-editable buffer "hello"))))

(ert-deftest neoment-compose-send-again ()
  (let ((attachment '(:filename "a.png" :url "mxc://s/a" :mimetype "image/png")))
    (dolist (args (list nil
                        (list :thread-root-id "$root")
                        (list :attachment attachment)
                        (list :thread-root-id "$root" :attachment attachment)))
      (neoment-compose-sending-test
        (let ((buffer (apply #'neoment-compose-test--start-edit " hello @bob:s" args)))
          (neoment-compose-test--answer neoment-compose-test-network-error)
          (with-current-buffer buffer (neoment-compose-send-and-close))
          (pcase-let ((`(,first ,second) neoment-test--requests))
            (should (equal (plist-get first :json) (plist-get second :json)))
            ;; The transaction id included.
            (should (equal (plist-get first :url) (plist-get second :url))))
          (should (buffer-live-p buffer))
          (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
          (should-not (buffer-live-p buffer)))))))

(ert-deftest neoment-compose-send-again-changed ()
  (neoment-compose-sending-test
    (let* ((message (neoment-message--create :id "$m" :sender "@me:s" :content "hello"))
           (buffer (neoment-compose-test--start
                    "!" :relation (list :type 'replace :message message))))
      (neoment-compose-test--answer neoment-compose-test-network-error)
      (with-current-buffer buffer
        (goto-char (point-max))
        (insert " all")
        (neoment-compose-send-and-close))
      (pcase-let ((`(,first ,second) neoment-test--requests))
        (should-not (equal (plist-get first :url) (plist-get second :url)))
        (should (equal (neoment-json-get (plist-get second :json) 'm.new_content 'body)
                       "hello! all"))
        (should (equal (neoment-json-get (plist-get second :json) 'm.relates_to)
                       '((rel_type . "m.replace") (event_id . "$m"))))))))

(ert-deftest neoment-compose-send-cannot-start ()
  (dolist (case '((error "curl is missing") (quit)))
    (neoment-compose-sending-test
      (neoment-test-with-http (lambda (_) (signal (car case) (cdr case)))
        (let ((buffer (neoment-compose-test--start-edit "hello")))
          (should (equal neoment-test--messages
                         (list (concat "[Neoment] Error sending message: "
                                       (error-message-string case)))))
          (neoment-compose-test--should-be-editable buffer "hello"))))))

(ert-deftest neoment-compose-closed-while-sending ()
  (dolist (close (list #'neoment-compose-cancel #'kill-buffer))
    (dolist (case `((,neoment-compose-test-network-error
                     "[Neoment] Error sending message: Network error")
                    ((:ok ((event_id . "$sent"))))))
      (neoment-compose-sending-test
        (with-current-buffer (neoment-compose-test--start-edit "hello")
          (funcall close))
        (neoment-compose-test--answer (car case))
        (should (equal neoment-test--messages (cdr case)))
        (should-not (seq-some (lambda (buffer)
                                (eq (buffer-local-value 'major-mode buffer)
                                    'neoment-compose-mode))
                              (buffer-list)))))))

(ert-deftest neoment-compose-no-double-send ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-test--start-edit "ok")))
      (with-current-buffer buffer (neoment-compose-send-and-close))
      (should (= (length neoment-test--requests) 1))
      (should (neoment-test-message-p "This message is already being sent"))
      ;; The same text in another buffer is another message.
      (neoment-compose-test--start-edit "ok")
      (should (= (length (seq-uniq (neoment-test-request-urls))) 2)))))

(ert-deftest neoment-compose-client-reset-while-sending ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-test--start-edit "hello")))
      (neoment-client-reset "https://hs.example")
      (neoment-compose-test--should-be-editable buffer "hello"))))

(ert-deftest neoment-compose-session-expired-while-sending ()
  (neoment-compose-sending-test
    (let ((buffer (neoment-compose-test--start-edit "hello"))
          (neoment-http-unknown-token-function
           (lambda (_client _err _token _retry give-up)
             (neoment-client-reset "https://hs.example")
             (funcall give-up))))
      (neoment-compose-test--answer
       '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :error "Unknown token")))
      (should (neoment-test-message-p "Error sending message: Unknown token"))
      (neoment-compose-test--should-be-editable buffer "hello"))))

;;;; Typing notifications (issue #307)

(defvar neoment-compose-test--now 1000.0
  "Time returned by `float-time' in `neoment-compose-typing-test'.")

(defmacro neoment-compose-typing-test (&rest body)
  "Run BODY as `neoment-compose-test', with typing notifications on.
The time is `neoment-compose-test--now', and `other' is a second joined
room, !b:s.  No notice may be left at the end."
  (declare (indent 0))
  `(neoment-compose-test
     (let ((neoment-send-typing-notifications t)
           (neoment-compose--typing nil)
           (neoment-compose--typing-timer nil)
           (neoment-compose-test--now 1000.0)
           (other (neoment-get-room "!b:s"))
           (float-time (symbol-function 'float-time)))
       (ignore other)
       (cl-letf (((symbol-function 'float-time)
                  (lambda (&optional time)
                    (if time (funcall float-time time) neoment-compose-test--now))))
         (setf (neoment-client-synced-at neoment--client) neoment-compose-test--now)
         (save-window-excursion
           (unwind-protect (progn ,@body)
             (neoment-compose--typing-forget)
             (neoment-compose-test--kill-buffers)))))))

(defun neoment-compose-test--typing ()
  "Return the typing requests sent, as (ROOM-ID . TYPING), oldest first."
  (delq nil
        (mapcar (lambda (request)
                  (let ((url (plist-get request :url)))
                    (when (string-match "/rooms/\\([^/]+\\)/typing/" url)
                      (cons (url-unhex-string (match-string 1 url))
                            (eq (alist-get 'typing (plist-get request :json)) t)))))
                neoment-test--requests)))

(defun neoment-compose-test--typing-timers ()
  "Return the timers that end a typing notice."
  (seq-filter (lambda (timer)
                (eq (timer--function timer) #'neoment-compose--typing-stop))
              timer-list))

(defun neoment-compose-test--type (buffer text)
  "Insert TEXT at the end of the compose buffer BUFFER."
  (with-current-buffer buffer
    (goto-char (point-max))
    (insert text)))

(ert-deftest neoment-compose-set-typing-request ()
  (neoment-compose-test
    (neoment-api-set-typing "!r:s" t)
    (neoment-api-set-typing "!r:s" nil)
    (dolist (request neoment-test--requests)
      (should (eq (plist-get request :method) 'put))
      (should (equal (plist-get request :url)
                     (concat "https://hs.example/_matrix/client/v3"
                             "/rooms/%21r%3As/typing/%40me%3As"))))
    (should (equal (mapcar (lambda (r) (neoment-json-encode (plist-get r :json)))
                           neoment-test--requests)
                   '("{\"typing\":true,\"timeout\":30000}" "{\"typing\":false}")))))

(ert-deftest neoment-compose-typing-error-is-silent ()
  (neoment-compose-typing-test
    (neoment-test-with-http
        (lambda (_) '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "slow")))
      (let ((buffer (neoment-compose-open "!r:s")))
        (neoment-compose-test--type buffer "hi")
        (neoment-compose-test--type buffer " there")
        (should (equal (neoment-compose-test--typing) '(("!r:s" . t))))
        (should (equal (with-current-buffer buffer (buffer-string)) "hi there"))
        (should-not neoment-test--messages)))))

(ert-deftest neoment-compose-typing-signal-is-ignored ()
  ;; Starting a request can signal, as when curl is missing.
  (neoment-compose-typing-test
    (neoment-test-with-http (lambda (_) (error "Searching for program: curl"))
      (let ((buffer (neoment-compose-open "!r:s")))
        (neoment-compose-test--type buffer "hi")
        (with-current-buffer buffer
          (should (equal (buffer-string) "hi"))
          (should (memq #'neoment-compose--typing-after-change
                        after-change-functions)))
        (kill-buffer buffer)
        (should-not (buffer-live-p buffer))
        (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s"))))))))

(ert-deftest neoment-compose-typing-throttled ()
  (neoment-compose-typing-test
    (let ((buffer (neoment-compose-open "!r:s" :thread-root-id "$root")))
      (neoment-compose-test--type buffer "h")
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t))))
      (dolist (now '(1009.0 1019.0))
        (setq neoment-compose-test--now now)
        (neoment-compose-test--type buffer "h"))
      (should (= (length (neoment-compose-test--typing)) 1))
      (setq neoment-compose-test--now 1020.0)
      (neoment-compose-test--type buffer "h")
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s" . t))))
      ;; The 20 seconds count from the last request.
      (setq neoment-compose-test--now 1039.0)
      (neoment-compose-test--type buffer "h")
      (should (= (length (neoment-compose-test--typing)) 2)))))

(ert-deftest neoment-compose-typing-pause ()
  (neoment-compose-typing-test
    (let ((buffer (neoment-compose-open "!r:s")))
      (neoment-compose-test--type buffer "h")
      (let ((first (car (neoment-compose-test--typing-timers))))
        (neoment-compose-test--type buffer "i")
        ;; Each change restarts the one timer.
        (should-not (memq first timer-list)))
      (let ((timers (neoment-compose-test--typing-timers)))
        (should (= (length timers) 1))
        (should (< 8 (float-time (time-subtract (timer--time (car timers)) nil)) 11))
        (apply (timer--function (car timers)) (timer--args (car timers))))
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s"))))
      (should-not (neoment-compose-test--typing-timers))
      (neoment-compose-test--type buffer "!")
      (should (equal (neoment-compose-test--typing)
                     '(("!r:s" . t) ("!r:s") ("!r:s" . t)))))))

(ert-deftest neoment-compose-typing-cleared ()
  (neoment-compose-typing-test
    (let ((buffer (neoment-compose-open "!r:s")))
      (neoment-compose-test--type buffer " \n")
      (should-not (neoment-compose-test--typing))
      (neoment-compose-test--type buffer "hi")
      (with-current-buffer buffer (erase-buffer))
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s"))))
      (should-not (neoment-compose-test--typing-timers))
      (kill-buffer buffer)
      (should (= (length (neoment-compose-test--typing)) 2)))))

(ert-deftest neoment-compose-typing-closed ()
  (dolist (close (list #'neoment-compose-send-and-close #'neoment-compose-cancel
                       #'kill-buffer))
    (neoment-compose-typing-test
      (let ((buffer (neoment-compose-open "!r:s")))
        (neoment-compose-test--type buffer "hi")
        (with-current-buffer buffer (funcall close))
        (should-not (buffer-live-p buffer))
        (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s"))))
        (should-not (neoment-compose-test--typing-timers))))))

(ert-deftest neoment-compose-typing-while-sending ()
  (neoment-compose-typing-test
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((buffer (neoment-compose-test--start-edit "hi")))
        (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s"))))
        (neoment-compose-test--answer neoment-compose-test-network-error)
        (neoment-compose-test--type buffer "!")
        (should (equal (neoment-compose-test--typing)
                       '(("!r:s" . t) ("!r:s") ("!r:s" . t))))
        (with-current-buffer buffer (neoment-compose-send-and-close))
        (neoment-compose-test--answer '(:ok ((event_id . "$sent"))))
        (should-not (buffer-live-p buffer))
        (should (equal (neoment-compose-test--typing)
                       '(("!r:s" . t) ("!r:s") ("!r:s" . t) ("!r:s"))))))))

(ert-deftest neoment-compose-typing-unchanged-buffer ()
  (neoment-compose-typing-test
    (neoment-compose-open "!r:s")
    (neoment-compose-cancel)
    ;; The prefill of an edit is not typing, but changing it is.
    (let* ((message (neoment-message--create :id "$m" :sender "@me:s" :content "hello"))
           (buffer (neoment-compose-open
                    "!r:s" :relation (list :type 'replace :message message))))
      (should (equal (with-current-buffer buffer (buffer-string)) "hello"))
      (should-not neoment-test--requests)
      (neoment-compose-test--type buffer "!")
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t)))))))

(ert-deftest neoment-compose-typing-two-buffers-one-room ()
  (neoment-compose-typing-test
    (let ((reply (neoment-compose-open "!r:s"))
          (thread (neoment-compose-open "!r:s" :thread-root-id "$root")))
      (neoment-compose-test--type reply "a")
      (neoment-compose-test--type thread "b")
      ;; Neither clearing nor closing the other buffer ends the notice.
      (with-current-buffer reply (erase-buffer))
      (kill-buffer reply)
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t))))
      (kill-buffer thread)
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s")))))))

(ert-deftest neoment-compose-typing-other-room ()
  (neoment-compose-typing-test
    (let ((first (neoment-compose-open "!r:s"))
          (second (neoment-compose-open "!b:s")))
      (neoment-compose-test--type first "a")
      (neoment-compose-test--type second "b")
      (should (equal (neoment-compose-test--typing)
                     '(("!r:s" . t) ("!r:s") ("!b:s" . t))))
      (kill-buffer first)
      (should (= (length (neoment-compose-test--typing)) 3)))))

(ert-deftest neoment-compose-typing-option ()
  (neoment-compose-typing-test
    (let ((neoment-send-typing-notifications nil))
      (neoment-compose-test--type (neoment-compose-open "!r:s") "hi")
      (neoment-compose-send-and-close)
      (should neoment-test--requests)
      (should-not (neoment-compose-test--typing)))
    ;; Turned off while a notice is active.
    (let ((buffer (neoment-compose-open "!r:s")))
      (neoment-compose-test--type buffer "hi")
      (setq neoment-send-typing-notifications nil
            neoment-compose-test--now 1030.0)
      (neoment-compose-test--type buffer "!")
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t))))
      (kill-buffer buffer)
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t) ("!r:s")))))))

(ert-deftest neoment-compose-typing-not-allowed ()
  (neoment-compose-typing-test
    (let ((read-only (neoment-compose-open "!r:s"))
          (left (neoment-compose-open "!b:s")))
      (setf (neoment-room-power-levels room)
            (neoment-power-levels-from-content '((events_default . 50))))
      (remhash "!b:s" (neoment-client-rooms neoment--client))
      (neoment-compose-test--type read-only "hi")
      (neoment-compose-test--type left "hi")
      (should-not neoment-test--requests))))

(ert-deftest neoment-compose-typing-keeps-match-data ()
  (neoment-compose-typing-test
    (neoment-test-with-http (lambda (_) (string-match "x" "xx") '(:ok nil))
      (with-current-buffer (neoment-compose-open "!r:s")
        (string-match "b" "abc")
        (insert "hi")
        (should (equal (match-data) '(1 2)))
        (should (neoment-compose-test--typing))))))

(ert-deftest neoment-compose-typing-client-reset ()
  (neoment-compose-typing-test
    (let ((buffer (neoment-compose-open "!r:s")))
      (neoment-compose-test--type buffer "hi")
      (neoment-client-reset "https://hs.example")
      (should-not (neoment-compose-test--typing-timers))
      (kill-buffer buffer)
      (should (equal (neoment-compose-test--typing) '(("!r:s" . t)))))))

;;;; Local echoes (issue #328)

(defun neoment-compose-test--echo ()
  "Return the last local echo."
  (car (last neoment-echo--list)))

(ert-deftest neoment-compose-new-message-closes-at-once ()
  (dolist (args '(nil
                  (:relation reply)
                  (:thread-root-id "$root")
                  (:attachment (:filename "a.png" :url "mxc://s/a"
                                          :mimetype "image/png"))))
    (neoment-compose-sending-test
      (when (plist-get args :relation)
        (setq args (list :relation
                         (list :type 'reply
                               :message (neoment-message--create
                                         :id "$m" :sender "@alice:s" :content "x")))))
      (let* ((height (window-height room-window))
             (buffer (apply #'neoment-compose-test--start "hello" args)))
        (should-not (buffer-live-p buffer))
        (should (eq (selected-window) room-window))
        (should (= (window-height room-window) height))
        (should (= (length neoment-test--requests) 1))
        (should (string-search "hello (" (neoment-room-render "!r:s")))
        (should-not neoment-test--messages)))))

(ert-deftest neoment-compose-new-message-fails ()
  (neoment-compose-sending-test
    (neoment-compose-test--start "hello")
    (neoment-compose-test--answer neoment-compose-test-network-error)
    (should (equal neoment-test--messages
                   '("[Neoment] Message to dev not sent: Network error")))
    (should (one-window-p))
    ;; The room's buffer was closed and is opened again.
    (neoment-room-set-tracked room t)
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (should (string-search "hello\nNot sent: Network error."
                           (neoment-room-render "!r:s")))))

(ert-deftest neoment-compose-new-message-cannot-start ()
  (dolist (case '((error "curl is missing") (quit)))
    (neoment-compose-sending-test
      (neoment-test-with-http (lambda (_) (signal (car case) (cdr case)))
        (should-not (buffer-live-p (neoment-compose-test--start "hello")))
        (should (equal neoment-test--messages
                       (list (concat "[Neoment] Message to dev not sent: "
                                     (error-message-string case)))))
        (should (eq (neoment-echo-state (neoment-compose-test--echo)) 'failed))))))

(ert-deftest neoment-compose-no-echo-keeps-text ()
  (neoment-compose-sending-test
    (cl-letf (((symbol-function 'neoment-events-echo-message)
               (lambda (&rest _) (error "Broken"))))
      (neoment-compose-test--should-be-editable
       (neoment-compose-test--start "hello") "hello"))
    (should-not neoment-echo--list)))

(ert-deftest neoment-compose-received-although-failed ()
  (neoment-compose-sending-test
    (neoment-compose-test--start "hello")
    (neoment-events-handle
     room (neoment-test-echo-event (neoment-compose-test--echo) "$1"))
    (neoment-compose-test--answer neoment-compose-test-network-error)
    (should-not neoment-echo--list)
    (should-not neoment-test--messages)))

(ert-deftest neoment-compose-echo-sent-again ()
  (neoment-compose-sending-test
    (neoment-compose-test--start
     "look @bob:s" :thread-root-id "$root"
     :relation (list :type 'reply :message (neoment-message--create
                                            :id "$m" :sender "@alice:s" :content "x"))
     :attachment '(:filename "a.png" :url "mxc://s/a" :mimetype "image/png"))
    (let ((echo (neoment-compose-test--echo)))
      (neoment-compose-test--answer neoment-compose-test-network-error)
      (neoment-compose-send-echo echo)
      (should (eq (neoment-echo-state echo) 'sending))
      (should (= (length neoment-test--requests) 2))
      (pcase-let ((`(,first ,second) neoment-test--requests))
        (should (equal (plist-get first :url) (plist-get second :url)))
        (should (equal (plist-get first :json) (plist-get second :json))))
      ;; The first request had reached the server.
      (neoment-events-handle room (neoment-test-echo-event echo "$1"))
      (neoment-compose-test--answer '(:ok ((event_id . "$1"))))
      (should-not neoment-echo--list)))
  (neoment-compose-sending-test
    (neoment-compose-test--start "ok")
    (neoment-compose-test--start "ok")
    (should (= (length (seq-uniq (neoment-test-request-urls))) 2))
    (should (= (length neoment-echo--list) 2))))

(ert-deftest neoment-compose-send-refused-when-not-joined ()
  (dolist (leave (list (lambda () (neoment-remove-room "!r:s"))
                       (lambda () (neoment-client-reset "https://hs.example"))))
    (neoment-compose-sending-test
      (let ((buffer (neoment-compose-open "!r:s")))
        (insert "hello")
        (funcall leave)
        (with-current-buffer buffer (neoment-compose-send-and-close))
        (should (neoment-test-message-p "You are not in this room"))
        (should-not neoment-test--requests)
        (should-not neoment-echo--list)
        (neoment-compose-test--should-be-editable buffer "hello")))))

(defmacro neoment-compose-unsent-test (&rest body)
  "Run BODY as `neoment-compose-sending-test', recording the shown buffers.
They are in `shown'.  The buffer of unsent texts is killed around BODY."
  (declare (indent 0))
  `(cl-flet ((kill-unsent ()
               (when (get-buffer "*neoment-unsent*")
                 (kill-buffer "*neoment-unsent*"))))
     (kill-unsent)
     (unwind-protect
         (neoment-compose-sending-test
           (let ((shown nil))
             (cl-letf (((symbol-function 'neoment--defer)
                        (lambda (function &rest args)
                          (should (eq function #'display-buffer))
                          (push (car args) shown))))
               ,@body)))
       (kill-unsent))))

(defun neoment-compose-test--unsent ()
  "Return the text of the buffer of unsent texts, or nil."
  (when-let* ((buffer (get-buffer "*neoment-unsent*")))
    (with-current-buffer buffer (buffer-string))))

(ert-deftest neoment-compose-unsent-when-session-expires ()
  (neoment-compose-unsent-test
    (neoment-test-send "earlier")
    (neoment-compose-test--answer neoment-compose-test-network-error)
    (neoment-test-send "confirmed")
    (neoment-compose-test--answer '(:ok ((event_id . "$1"))))
    (neoment-test-send "hello")
    (setq neoment-test--messages nil)
    (let ((neoment-http-unknown-token-function
           (lambda (_client _err _token _retry give-up)
             (neoment-client-reset "https://hs.example")
             (funcall give-up))))
      (neoment-compose-test--answer
       '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :error "Unknown token"))))
    (should-not neoment-echo--list)
    (should-not neoment-test--messages)
    (should (equal (neoment-compose-test--unsent)
                   (concat "Message to dev, not confirmed by the server:\nearlier\n\n"
                           "Message to dev, not confirmed by the server:\nhello\n\n")))
    (should (equal shown (list (get-buffer "*neoment-unsent*"))))))

(ert-deftest neoment-compose-unsent-when-removed-from-room ()
  (neoment-compose-unsent-test
    (neoment-get-room "!b:s")
    (neoment-compose-send "!b:s" "other")
    (neoment-test-send "hello")
    (neoment-compose-test--answer neoment-compose-test-network-error)
    (neoment-remove-room "!r:s")
    (should (string-search "dev" (neoment-compose-test--unsent)))
    (should (string-search "hello" (neoment-compose-test--unsent)))
    (should-not (string-search "other" (neoment-compose-test--unsent)))
    (should (= (length neoment-echo--list) 1))
    ;; Added to what the buffer holds.
    (neoment-remove-room "!b:s")
    (should (string-match-p "hello\\(.\\|\n\\)*other" (neoment-compose-test--unsent)))))

(ert-deftest neoment-compose-confirmed-is-not-unsent ()
  (neoment-compose-unsent-test
    (neoment-test-send "hello")
    (neoment-compose-test--answer '(:ok ((event_id . "$1"))))
    (neoment-client-reset "https://hs.example")
    (should-not neoment-echo--list)
    (should-not shown)
    (should-not (neoment-compose-test--unsent))))

(ert-deftest neoment-compose-marker-stays-on-later-message ()
  (dolist (retry '(t nil))
    (neoment-compose-sending-test
      (cl-flet ((answer (index id)
                  (neoment-test-answer-send index `(:ok ((event_id . ,id))))))
        (let ((one (neoment-test-send "one")))
          (when retry
            (neoment-test-answer-send 0 neoment-compose-test-network-error))
          (let ((two (neoment-test-send "two")))
            (answer 1 "$2")
            ;; Its echo is gone when the first message is confirmed.
            (neoment-events-handle room (neoment-test-echo-event two "$2")))
          (should (equal (neoment-room-fully-read room) "$2"))
          (when retry
            (neoment-compose-send-echo one))
          (answer (if retry 2 0) "$1")
          (should (equal (neoment-room-fully-read room) "$2"))
          ;; A later message moves it.
          (neoment-test-send "three")
          (answer (if retry 3 2) "$3")
          (should (equal (neoment-room-fully-read room) "$3")))))))

(ert-deftest neoment-compose-late-error-of-earlier-attempt ()
  (neoment-compose-sending-test
    (let ((callbacks nil))
      (cl-letf (((symbol-function 'neoment-http-request)
                 (lambda (&rest args)
                   (push (plist-get args :callback) callbacks)
                   (unless (cdr callbacks)
                     (signal 'quit nil)))))
        (let ((echo (neoment-test-send "hello")))
          (neoment-compose-send-echo echo)
          (funcall (car callbacks) '(:ok ((event_id . "$1"))))
          (setq neoment-test--messages nil)
          (funcall (cadr callbacks) neoment-compose-test-network-error)
          (should (eq (neoment-echo-state echo) 'sent))
          (should-not neoment-test--messages))))))

;;;; Stickers

(defconst neoment-compose-test-sticker
  '(:url "mxc://s/w" :body "Waving" :shortcode "wave"
         :info ((w . 128) (h . 128) (mimetype . "image/png") (size . 4000)))
  "A sticker plist with full info.")

(ert-deftest neoment-compose-sticker-content ()
  (neoment-compose-test
    ;; Full info.
    (should (equal (neoment-compose-sticker-content neoment-compose-test-sticker)
                   '((body . "Waving") (url . "mxc://s/w")
                     (info . ((w . 128) (h . 128) (size . 4000)
                              (mimetype . "image/png")))
                     (m.mentions))))
    ;; No body or info: the shortcode and `{}'.
    (let ((content (neoment-compose-sticker-content
                    '(:url "mxc://s/w" :shortcode "wave" :body ""))))
      (should (equal (alist-get 'body content) "wave"))
      (should (assq 'info content))
      (should (string-search "\"info\":{}" (neoment-json-encode content))))
    ;; Invalid fields are dropped; an info that is not an object gives {}.
    (should (equal (alist-get 'info (neoment-compose-sticker-content
                                     '(:url "mxc://s/w" :shortcode "wave"
                                            :info ((w . -1) (h . 2) (mimetype . 5)
                                                   (size . 1.5)))))
                   '((h . 2))))
    (should (null (alist-get 'info (neoment-compose-sticker-content
                                    '(:url "mxc://s/w" :shortcode "w" :info "x")))))
    ;; A thread relation, falling back unless it is a reply.
    (should (equal (alist-get 'm.relates_to
                              (neoment-compose-sticker-content
                               neoment-compose-test-sticker :thread-root-id "$root"))
                   '((rel_type . "m.thread") (event_id . "$root") (is_falling_back . t))))
    (should (equal (alist-get 'm.relates_to
                              (neoment-compose-sticker-content
                               neoment-compose-test-sticker :thread-root-id "$root"
                               :reply-to "$m"))
                   '((rel_type . "m.thread") (event_id . "$root")
                     (m.in_reply_to . ((event_id . "$m"))))))
    ;; A reply in the main timeline.
    (should (equal (alist-get 'm.relates_to
                              (neoment-compose-sticker-content
                               neoment-compose-test-sticker :reply-to "$m"))
                   '((m.in_reply_to . ((event_id . "$m"))))))
    (should-not (assq 'm.relates_to (neoment-compose-sticker-content
                                     neoment-compose-test-sticker)))))

(ert-deftest neoment-compose-sticker-mentions ()
  (neoment-compose-test
    ;; Always present, `{}' when not a reply, so no keyword matching.
    (should (string-search "\"m.mentions\":{}"
                           (neoment-json-encode
                            (neoment-compose-sticker-content
                             neoment-compose-test-sticker))))
    ;; A reply mentions its sender.
    (should (equal (alist-get 'm.mentions
                              (neoment-compose-sticker-content
                               neoment-compose-test-sticker
                               :reply-to "$m" :reply-sender "@bob:s"))
                   '((user_ids . ["@bob:s"]))))
    ;; Also in a thread.
    (should (equal (alist-get 'm.mentions
                              (neoment-compose-sticker-content
                               neoment-compose-test-sticker :thread-root-id "$root"
                               :reply-to "$m" :reply-sender "@bob:s"))
                   '((user_ids . ["@bob:s"]))))
    ;; A reply to oneself mentions nobody.
    (let ((content (neoment-compose-sticker-content
                    neoment-compose-test-sticker
                    :reply-to "$m" :reply-sender (neoment-user-id))))
      (should (assq 'm.mentions content))
      (should-not (alist-get 'm.mentions content)))
    ;; The sender is sent along.
    (neoment-compose-send-sticker "!r:s" neoment-compose-test-sticker
                                  :reply-to "$m" :reply-sender "@bob:s")
    (should (equal (alist-get 'm.mentions
                              (plist-get (car neoment-test--requests) :json))
                   '((user_ids . ["@bob:s"]))))))

(ert-deftest neoment-compose-send-sticker ()
  (neoment-compose-test
    (puthash "main" (cons 1 "$h") (neoment-room-read-holds room))
    (neoment-compose-send-sticker "!r:s" neoment-compose-test-sticker)
    ;; Sent in the main timeline: the hold ends.
    (should-not (gethash "main" (neoment-room-read-holds room)))
    (let ((request (car neoment-test--requests)))
      (should (eq (plist-get request :method) 'put))
      (should (string-match-p
               "/_matrix/client/v3/rooms/%21r%3As/send/m\\.sticker/[^/]+\\'"
               (plist-get request :url)))
      (should (equal (plist-get request :json)
                     (neoment-compose-sticker-content neoment-compose-test-sticker))))
    (should (equal (neoment-room-fully-read room) "$sent"))
    (should (neoment-test-message-p "Sending sticker...")))
  ;; In a thread the hold stays.
  (neoment-compose-test
    (puthash "main" (cons 1 "$h") (neoment-room-read-holds room))
    (neoment-compose-send-sticker "!r:s" neoment-compose-test-sticker
                                  :thread-root-id "$root")
    (should (gethash "main" (neoment-room-read-holds room)))
    (should (equal (neoment-room-fully-read room) "$sent")))
  ;; A failure is shown as an error.
  (neoment-compose-test
    (neoment-test-with-http (lambda (_) '(:error (:status 403 :error "Forbidden")))
      (neoment-compose-send-sticker "!r:s" neoment-compose-test-sticker
                                    :thread-root-id "$root")
      (should (seq-find (lambda (m) (string-search "Sticker not sent: " m))
                        neoment-test--messages))
      (should-not (neoment-room-fully-read room)))))

(provide 'neoment-compose-test)
;;; neoment-compose-test.el ends here
