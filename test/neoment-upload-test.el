;;; neoment-upload-test.el --- Tests for uploads to encrypted rooms  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issue #364: a file for an encrypted room is encrypted before it is
;; uploaded, and the files made for an upload are always deleted.  The fake
;; helper runs as a process, and "encrypts" with ROT13: SECRET is FRPERG.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-compose)
(require 'neoment-media)
(require 'neoment-moderation)
(require 'neoment-profile)
(require 'neoment-crypto-test)
(require 'neoment-encrypt-test)

(defvar neoment-upload-test--uploads nil
  "The uploads, oldest first, as (BYTES TYPE QUERY FILE CALLBACK).")

(defvar neoment-upload-test--answers nil
  "The answers to the next uploads, by default `pending'.")

(defvar neoment-upload-test--shown nil
  "What was given to `message'.")

(defconst neoment-upload-test-uploaded '(:ok ((content_uri . "mxc://s/up"))))

(defun neoment-upload-test-serve (request)
  "Return the result of the HTTP REQUEST."
  (if (not (string-search "/upload" (plist-get request :url)))
      'pending
    (setq neoment-upload-test--uploads
          (append neoment-upload-test--uploads
                  (list (list (with-temp-buffer
                                (insert-file-contents-literally (plist-get request :body-file))
                                (buffer-string))
                              (plist-get request :content-type) (plist-get request :query)
                              (plist-get request :body-file) (plist-get request :callback)))))
    (or (pop neoment-upload-test--answers) 'pending)))

(defmacro neoment-upload-test (encryption &rest body)
  "Run BODY in the buffer of `room' (!r:s) with ENCRYPTION and a ready helper.
Temporary files go to a directory of the test."
  (declare (indent 1))
  `(neoment-crypto-test-decrypt
     (let ((neoment-upload-test--uploads nil)
           (neoment-upload-test--answers nil)
           (neoment-upload-test--shown nil)
           (neoment-media--temporary-files nil)
           (neoment-client-room-changed-functions nil)
           (temporary-file-directory
            (file-name-as-directory (expand-file-name "tmp" user-emacs-directory)))
           (buffer (generate-new-buffer "neoment-upload-test")))
       (make-directory temporary-file-directory)
       (setf (neoment-room-name room) "dev"
             (neoment-room-encryption room) ,encryption)
       (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore)
                 ((symbol-function 'message)
                  (lambda (format-string &rest args)
                    (when format-string
                      (push (apply #'format format-string args) neoment-upload-test--shown)))))
         (neoment-test-with-http #'neoment-upload-test-serve
           (neoment-crypto-test-start)
           (save-window-excursion
             (unwind-protect
                 (progn
                   (neoment-room--setup-buffer buffer "!r:s")
                   (switch-to-buffer buffer)
                   ,@body)
               (dolist (b (buffer-list))
                 (when (memq (buffer-local-value 'major-mode b)
                             '(neoment-room-mode neoment-compose-mode))
                   (kill-buffer b))))))))))

(defun neoment-upload-test-file ()
  "Return the file that the user picks."
  (expand-file-name "SECRET.png" user-emacs-directory))

(defun neoment-upload-test-press (key &optional text)
  "Upload a file, or for `U' a clipboard image, that holds TEXT, with KEY."
  (let ((text (or text "SECRET")))
    (write-region text nil (neoment-upload-test-file) nil 'silent)
    (cl-letf (((symbol-function 'read-file-name)
               (lambda (&rest _) (neoment-upload-test-file)))
              ((symbol-function 'neoment-media-clipboard-png)
               (lambda (file) (write-region text nil file nil 'silent) nil)))
      (call-interactively (keymap-lookup neoment-room-mode-map key)))))

(defun neoment-upload-test-answer (result)
  "Answer the last upload with RESULT."
  (funcall (nth 4 (car (last neoment-upload-test--uploads))) result))

(defun neoment-upload-test-temporary ()
  "Return the names of the temporary files left."
  (directory-files temporary-file-directory nil directory-files-no-dot-files-regexp))

(defun neoment-upload-test-should-hide ()
  "Check that nothing sent or shown holds the file, its name or its key."
  (let ((shown (format "%S %S %S %S"
                       (neoment-encrypt-test-printed)
                       (mapcar #'butlast neoment-upload-test--uploads)
                       neoment-test--messages neoment-upload-test--shown)))
    (should-not (string-search "SECRET" shown))
    (should-not (string-search "image/png" shown))
    (should-not (string-search (plist-get neoment-test-encryption :key) shown))))

(defun neoment-upload-test-should-be-ciphertext (upload &optional text)
  "Check that UPLOAD holds what the helper made of the file TEXT."
  (pcase-let ((`(,bytes ,type ,query ,file) upload))
    (should (equal bytes (or text "FRPERG")))
    (should (equal type "application/octet-stream"))
    (should-not query)
    (should (file-in-directory-p file temporary-file-directory))))

(defun neoment-upload-test-should-end (&rest errors)
  "Check that an upload failed with ERRORS, and that nothing is left."
  (should (equal neoment-test--messages
                 (mapcar (lambda (text) (concat "[Neoment] " text)) errors)))
  (should-not (neoment-encrypt-test-compose-buffers))
  (should-not (neoment-upload-test-temporary))
  (should-not neoment-media--temporary-files)
  (should (file-exists-p (neoment-upload-test-file))))

(defun neoment-upload-test-should-compose (key)
  "Check the compose buffer that opened for the encrypted upload with KEY."
  (let ((buffers (neoment-encrypt-test-compose-buffers)))
    (should (= (length buffers) 1))
    (let ((attachment (buffer-local-value 'neoment-compose--attachment (car buffers))))
      (if (equal key "u")
          (should (equal (plist-get attachment :filename) "SECRET.png"))
        (should (string-match-p "\\`neoment-clipboard-.*\\.png\\'"
                                (plist-get attachment :filename))))
      (should (equal (cddr attachment)
                     `(:mimetype "image/png" :size 6 :url "mxc://s/up"
                                 :encryption ,neoment-test-encryption)))
      (should (string-search (concat "with the attachment " (plist-get attachment :filename))
                             (buffer-name (car buffers))))))
  (should-not neoment-test--messages)
  (should-not (neoment-upload-test-temporary))
  (should-not neoment-media--temporary-files)
  (should (file-exists-p (neoment-upload-test-file))))

(defun neoment-upload-test-encrypt-room ()
  "Handle the event that makes !r:s encrypted."
  (neoment-events-handle (neoment-get-room "!r:s")
                         (neoment-test-event "m.room.encryption" :state-key ""
                                             :content '((algorithm . "m.megolm.v1.aes-sha2")))))

;;;; Uploads that work

(ert-deftest neoment-upload-encrypted ()
  (dolist (key '("u" "U"))
    (dolist (encryption '(encrypted nil))
      (neoment-upload-test encryption
        (neoment-upload-test-press key)
        (should-not neoment-upload-test--uploads)
        (unless encryption
          (should-not (neoment-crypto-test-requests "encrypt_attachment"))
          (neoment-encrypt-test-reply "/state/m.room.encryption/"
                                      '(:ok ((algorithm . "m.megolm.v1.aes-sha2")))))
        (neoment-crypto-test-wait neoment-upload-test--uploads)
        (neoment-upload-test-should-be-ciphertext (car neoment-upload-test--uploads))
        (should (= (file-modes (nth 3 (car neoment-upload-test--uploads))) #o600))
        (neoment-upload-test-answer neoment-upload-test-uploaded)
        (neoment-upload-test-should-compose key)
        (should (= (length neoment-upload-test--uploads) 1))
        (neoment-upload-test-should-hide)))))

(ert-deftest neoment-upload-encrypted-during-token-wait ()
  (dolist (key '("u" "U"))
    (dolist (how '(stale 401))
      (neoment-upload-test 'unencrypted
        (neoment-encrypt-test-token how
          (when (eq how 401) (push neoment-encrypt-test-401 neoment-upload-test--answers))
          (neoment-upload-test-press key)
          ;; The first request was sent while the room was unencrypted.
          (setq neoment-upload-test--uploads nil
                neoment-test--requests nil)
          (neoment-upload-test-encrypt-room)
          (go)
          (neoment-crypto-test-wait neoment-upload-test--uploads)
          (neoment-upload-test-should-be-ciphertext (car neoment-upload-test--uploads))
          (neoment-upload-test-answer neoment-upload-test-uploaded)
          (neoment-upload-test-should-compose key)
          (neoment-upload-test-should-hide))))))

(ert-deftest neoment-upload-ciphertext-after-token-wait ()
  (neoment-upload-test 'encrypted
    (let ((waiting nil))
      (let ((neoment-http-unknown-token-function
             (lambda (_client _err _token retry _fail) (setq waiting retry))))
        (push neoment-encrypt-test-401 neoment-upload-test--answers)
        (neoment-upload-test-press "U")
        (neoment-crypto-test-wait waiting)
        (funcall waiting)
        (should (= (length neoment-upload-test--uploads) 2))
        (dolist (upload neoment-upload-test--uploads)
          (neoment-upload-test-should-be-ciphertext upload))
        (neoment-upload-test-answer neoment-upload-test-uploaded)
        (neoment-upload-test-should-compose "U")))))

(ert-deftest neoment-upload-encrypted-during-plain-upload ()
  (dolist (key '("u" "U"))
    (neoment-upload-test 'unencrypted
      (neoment-upload-test-press key)
      (should (= (length neoment-upload-test--uploads) 1))
      (neoment-upload-test-encrypt-room)
      (neoment-upload-test-answer '(:ok ((content_uri . "mxc://s/plain"))))
      (should-not (neoment-encrypt-test-compose-buffers))
      (setq neoment-upload-test--uploads nil
            neoment-test--requests nil)
      (neoment-crypto-test-wait neoment-upload-test--uploads)
      (neoment-upload-test-should-be-ciphertext (car neoment-upload-test--uploads))
      (neoment-upload-test-answer neoment-upload-test-uploaded)
      (neoment-upload-test-should-compose key)
      (neoment-upload-test-should-hide))))

(ert-deftest neoment-upload-unencrypted ()
  (dolist (key '("u" "U"))
    (dolist (encryption '(unencrypted nil))
      (neoment-upload-test encryption
        (neoment-upload-test-press key)
        (unless encryption
          (should-not neoment-upload-test--uploads)
          (neoment-encrypt-test-reply "/state/m.room.encryption/" neoment-encrypt-test-404))
        (pcase-let ((`((,bytes ,type ,query ,file)) neoment-upload-test--uploads))
          (should (equal bytes "SECRET"))
          (should (equal type "image/png"))
          (should (equal query `((filename . ,(file-name-nondirectory file)))))
          (neoment-upload-test-answer neoment-upload-test-uploaded)
          (should (equal (buffer-local-value 'neoment-compose--attachment
                                             (car (neoment-encrypt-test-compose-buffers)))
                         (list :filename (file-name-nondirectory file) :url "mxc://s/up"
                               :mimetype "image/png" :size 6))))
        (should-not (neoment-crypto-test-requests "encrypt_attachment"))
        (should-not (neoment-upload-test-temporary))
        (should-not neoment-media--temporary-files)
        (should (file-exists-p (neoment-upload-test-file)))))))

(ert-deftest neoment-upload-in-thread-and-sent ()
  ;; From the key to the encrypted message.
  (neoment-upload-test 'encrypted
    (setq neoment--thread-root-id "$root")
    (push neoment-upload-test-uploaded neoment-upload-test--answers)
    (neoment-upload-test-press "u")
    (neoment-crypto-test-wait (neoment-encrypt-test-compose-buffers))
    (setf (neoment-room-members-complete room) t
          (neoment-room-encryption-settings room) '((algorithm . "m.megolm.v1.aes-sha2"))
          (neoment-room-history-visibility room) "shared"
          (neoment-crypto--state-checked neoment-crypto--state) t
          (neoment-crypto--state-round neoment-crypto--state) nil)
    (with-current-buffer (car (neoment-encrypt-test-compose-buffers))
      (insert "SECRET caption")
      (neoment-compose-send-and-close))
    (neoment-crypto-test-wait (neoment-test-requests-to "/send/"))
    (should (string-search "/send/m.room.encrypted/"
                           (plist-get (car (neoment-test-requests-to "/send/")) :url)))
    (let ((content (neoment-json-decode
                    (alist-get 'content (car (neoment-crypto-test-requests "encrypt"))))))
      (should (equal (alist-get 'file content) (neoment-test-file "mxc://s/up")))
      (should-not (assq 'url content))
      (should (equal (alist-get 'body content) "SECRET caption"))
      (should (equal (alist-get 'filename content) "SECRET.png"))
      (should (equal (alist-get 'info content) '((mimetype . "image/png") (size . 6))))
      (should (equal (neoment-json-get content 'm.relates_to 'event_id) "$root")))
    (neoment-upload-test-should-hide)))

;;;; Uploads that fail

(ert-deftest neoment-upload-helper-not-ready ()
  ;; The room is known to be encrypted, or turns out to be.
  (pcase-dolist (`(,status . ,refusal)
                 '((off . "This room is encrypted and encryption is off")
                   (missing . "This room is encrypted; sending needs the encryption helper")
                   (starting . "This room is encrypted and encryption is still starting")))
    (dolist (key '("u" "U"))
      (dolist (encryption '(encrypted nil))
        (neoment-upload-test encryption
          (pcase status
            ('starting (setf (neoment-crypto--state-ready-since neoment-crypto--state) nil))
            (_ (neoment-crypto-stop)))
          (when (eq status 'missing) (setq neoment-crypto-program "neoment-no-such-program"))
          (neoment-upload-test-press key)
          (unless encryption
            (neoment-encrypt-test-reply "/state/m.room.encryption/"
                                        '(:ok ((algorithm . "x")))))
          (neoment-upload-test-should-end refusal)
          (should-not neoment-upload-test--uploads)
          (neoment-upload-test-should-hide))))))

(ert-deftest neoment-upload-check-fails ()
  (dolist (key '("u" "U"))
    (neoment-upload-test nil
      (neoment-upload-test-press key)
      (neoment-encrypt-test-reply "/state/m.room.encryption/" neoment-encrypt-test-500)
      (neoment-upload-test-should-end "Could not check whether the room is encrypted")
      (should-not neoment-upload-test--uploads))))

(ert-deftest neoment-upload-encryption-fails ()
  (dolist (key '("u" "U"))
    (pcase-dolist (`(,text . ,reason)
                   '(("error:file_error SECRET" . "no")
                     ("error:bad_request SECRET" . "no")
                     ("die SECRET" . "The encryption helper crashed")
                     ("hang SECRET" . "The encryption helper did not answer")))
      (ert-info ((format "%s %s" key text))
        (neoment-upload-test 'encrypted
          (neoment-upload-test-press key text)
          (let ((err (concat "Error uploading file: " reason)))
            (neoment-crypto-test-wait (neoment-test-message-p err))
            (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
            (accept-process-output nil 0.05)
            (setq neoment-test--messages
                  (delete "[Neoment] The encryption helper crashed, starting it again"
                          neoment-test--messages))
            (neoment-upload-test-should-end err))
          (should-not neoment-upload-test--uploads)
          (neoment-upload-test-should-hide)
          ;; The same key works again.
          (setq neoment-test--messages nil)
          (neoment-upload-test-press key)
          (neoment-crypto-test-wait neoment-upload-test--uploads)
          (neoment-upload-test-answer neoment-upload-test-uploaded)
          (neoment-upload-test-should-compose key))))))

(ert-deftest neoment-upload-helper-stops ()
  (dolist (key '("u" "U"))
    (dolist (again '(nil t))
      (neoment-upload-test 'encrypted
        (neoment-upload-test-press key "hang SECRET")
        (neoment-crypto-test-wait (seq-some (lambda (name) (string-prefix-p "neoment-upload-" name))
                                            (neoment-upload-test-temporary)))
        (neoment-crypto-stop)
        ;; As `neoment-crypto-install' does.
        (when again (neoment-crypto-test-start))
        (neoment-crypto-test-wait neoment-test--messages)
        (neoment-upload-test-should-end
         "Error uploading file: the encryption helper stopped")
        (should-not neoment-upload-test--uploads)
        (neoment-upload-test-should-hide)))))

(ert-deftest neoment-upload-unusable-answers ()
  (dolist (key '("u" "U"))
    (pcase-dolist (`(,text ,answer ,reason)
                   `(("SECRET" (:error (:status 413 :errcode "M_TOO_LARGE" :error "Too large"))
                      "Too large")
                     ("SECRET" (:error (:error "Network error")) "Network error")
                     ("SECRET" (:ok nil) "The encrypted file is not usable")
                     ("SECRET" (:ok ((content_uri . 3))) "The encrypted file is not usable")
                     ("no file SECRET" ,neoment-upload-test-uploaded
                      "The encrypted file is not usable")
                     ("bad file SECRET" ,neoment-upload-test-uploaded
                      "The encrypted file is not usable")))
      (neoment-upload-test 'encrypted
        (push answer neoment-upload-test--answers)
        (neoment-upload-test-press key text)
        (neoment-crypto-test-wait neoment-test--messages)
        (neoment-upload-test-should-end (concat "Error uploading file: " reason))
        (should (= (length neoment-upload-test--uploads) 1))
        (neoment-upload-test-should-hide)))))

(ert-deftest neoment-upload-plain-fails ()
  (dolist (key '("u" "U"))
    (neoment-upload-test 'unencrypted
      (push '(:error (:error "Network error")) neoment-upload-test--answers)
      (neoment-upload-test-press key)
      (neoment-upload-test-should-end "Error uploading file: Network error"))))

(ert-deftest neoment-upload-cannot-start ()
  ;; A Lisp error, or `C-g', at each step.
  (dolist (signal '((error "Broken") (quit)))
    (dolist (key '("u" "U"))
      (pcase-dolist (`(,function . ,encryption)
                     '((neoment-media-mimetype . encrypted)
                       (neoment-crypto-encrypt-file . encrypted)
                       (neoment-media--upload-encrypted . encrypted)
                       (neoment-http-request . encrypted)
                       (neoment-api-check-can-send . unencrypted)
                       (neoment-media-mimetype . unencrypted)
                       (neoment-http-request . unencrypted)))
        (ert-info ((format "%s %s %s %s" (car signal) key function encryption))
          (neoment-upload-test encryption
            (let ((old (symbol-function function)))
              (cl-letf (((symbol-function function)
                         (lambda (&rest args)
                           ;; Not the requests of the helper.
                           (if (or (not (eq function 'neoment-http-request))
                                   (string-search "/upload" (plist-get args :url)))
                               (signal (car signal) (cdr signal))
                             (apply old args)))))
                (neoment-upload-test-press key)
                (neoment-crypto-test-wait neoment-test--messages)))
            (neoment-upload-test-should-end
             (concat "Error uploading file: " (if (eq (car signal) 'quit) "Quit" "Broken")))
            (should-not neoment-upload-test--uploads)
            (neoment-upload-test-should-hide)))))))

(ert-deftest neoment-upload-clipboard-fails ()
  (dolist (signal '((error "Broken") (quit) nil))
    (neoment-upload-test 'encrypted
      (write-region "x" nil (neoment-upload-test-file) nil 'silent)
      (cl-letf (((symbol-function 'neoment-media-clipboard-png)
                 (lambda (file)
                   (write-region "SECRET" nil file nil 'silent)
                   (if signal (signal (car signal) (cdr signal)) "No image"))))
        (condition-case nil
            (neoment-room-upload-clipboard-image)
          ((error quit) nil)))
      (apply #'neoment-upload-test-should-end (and (null signal) '("No image")))
      (should-not neoment-upload-test--uploads))))

(ert-deftest neoment-upload-room-left ()
  (dolist (key '("u" "U"))
    (dolist (step '(encrypting uploading plain))
      (dolist (rejoin '(nil t))
        (neoment-upload-test (if (eq step 'plain) 'unencrypted 'encrypted)
          (neoment-upload-test-press key)
          (when (eq step 'uploading) (neoment-crypto-test-wait neoment-upload-test--uploads))
          (neoment-remove-room "!r:s")
          (when rejoin (neoment-get-room "!r:s"))
          (unless (eq step 'encrypting)
            (neoment-upload-test-answer neoment-upload-test-uploaded))
          (neoment-crypto-test-wait neoment-test--messages)
          (neoment-upload-test-should-end "You are not in this room")
          (should (= (length neoment-upload-test--uploads) (if (eq step 'encrypting) 0 1)))
          (unless (eq step 'plain) (neoment-upload-test-should-hide)))))))

;;;; End of the session

(ert-deftest neoment-upload-session-ends ()
  (dolist (end (list #'neoment-http-shutdown
                     (lambda () (neoment-client-reset "https://hs.example"))
                     (lambda ()
                       (should (memq 'neoment-media--delete-temporary-files-at-exit
                                     (default-value 'kill-emacs-hook)))
                       (neoment-media--delete-temporary-files-at-exit))))
    (dolist (key '("u" "U"))
      (dolist (step '(checking queued encrypting uploading plain))
        (ert-info ((format "%s %s %s" end key step))
          (neoment-upload-test (pcase step ('checking nil) ('plain 'unencrypted) (_ 'encrypted))
            (neoment-upload-test-press key (if (eq step 'encrypting) "hang SECRET" "SECRET"))
            (pcase step
              ('encrypting
               (neoment-crypto-test-wait
                (seq-some (lambda (name) (string-prefix-p "neoment-upload-" name))
                          (neoment-upload-test-temporary))))
              ('uploading (neoment-crypto-test-wait neoment-upload-test--uploads)))
            (let ((uploads neoment-upload-test--uploads)
                  (requests neoment-test--requests))
              (funcall end)
              (should-not (neoment-upload-test-temporary))
              (accept-process-output nil 0.1)
              (should (eq neoment-upload-test--uploads uploads))
              (should (eq neoment-test--requests requests)))
            (unless (string-search "at-exit" (format "%S" end))
              (neoment-upload-test-should-end)
              (should-not (neoment-crypto-test-processes)))
            (unless (eq step 'plain) (neoment-upload-test-should-hide))))))))

;;;; The two upload functions

(defun neoment-upload-test-callers (regexp)
  "Return the (FILE FUNCTION) in which the code of Neoment matches REGEXP."
  (let ((directory (file-name-directory (locate-library "neoment-http.el")))
        (found nil))
    (dolist (file (directory-files directory t "\\`neoment.*\\.el\\'"))
      (with-temp-buffer
        (insert-file-contents file)
        (emacs-lisp-mode)
        (while (re-search-forward regexp nil t)
          ;; Not the names in docstrings and comments.
          (unless (and (nth 8 (syntax-ppss)) (not (string-search "/" regexp)))
            (let ((function (save-excursion
                              (beginning-of-defun)
                              (nth 1 (read (current-buffer))))))
              (unless (string-search (symbol-name function) regexp)
                (push (list (file-name-nondirectory file) function) found)))))))
    (nreverse found)))

(ert-deftest neoment-upload-two-functions ()
  (should (equal (neoment-upload-test-callers "/media/v3/upload")
                 '(("neoment-media.el" neoment-media-upload)
                   ("neoment-media.el" neoment-media--upload-encrypted))))
  (should (equal (neoment-upload-test-callers "\\_<neoment-media-upload\\_>")
                 '(("neoment-media.el" neoment-media--upload-and-compose)
                   ;; Avatars, which are public.
                   ("neoment-moderation.el" neoment-moderation--upload-avatar)
                   ("neoment-profile.el" neoment-profile--set-avatar)
                   ("neoment-profile.el" neoment-profile--set-room-avatar)))))

(ert-deftest neoment-upload-avatars-in-plaintext ()
  (neoment-upload-test 'encrypted
    (let ((file (neoment-upload-test-file)))
      (neoment-test-write-image file 'png)
      (dolist (upload (list (lambda () (neoment-profile--set-avatar file))
                            (lambda () (neoment-profile--set-room-avatar "!r:s" file))
                            (lambda () (neoment-moderation--upload-avatar "!r:s" file))))
        (setq neoment-upload-test--uploads nil)
        (funcall upload)
        (pcase-let ((`((,bytes ,type ,query ,_)) neoment-upload-test--uploads))
          (should (string-search "PNG" bytes))
          (should (equal type "image/png"))
          (should (equal query '((filename . "SECRET.png"))))))
      (should-not (neoment-crypto-test-requests "encrypt_attachment")))))

(provide 'neoment-upload-test)
;;; neoment-upload-test.el ends here
