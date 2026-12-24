;;; neoment-account.el --- Account management  -*- lexical-binding: t; -*-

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

;; Changing the password, managing the email addresses of the account
;; and deactivating it.  The requests that need the user to prove who
;; they are go through User-Interactive Auth (`neoment-uia').  For an
;; account that logged in with OAuth, the server does not offer these
;; endpoints, so the account management page of the server is opened
;; instead.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'transient)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-auth)
(require 'neoment-uia)
(require 'neoment-sync)
(require 'neoment-rooms)

(defconst neoment-account-emails-buffer-name "*neoment: emails*"
  "Name of the email addresses buffer.")

(defconst neoment-account--profile-actions '(("org.matrix.profile"))
  "Account page actions that show the profile of the account.")

(defconst neoment-account--deactivate-actions '(("org.matrix.account_deactivate"))
  "Account page actions that deactivate the account.")

(defconst neoment-account--not-oauth
  "The account page is only used by accounts that log in with OAuth"
  "Message shown when the account page is asked for outside OAuth.")

;;;; Helpers

(defun neoment-account--cancel ()
  "Show that the operation was canceled."
  (neoment-notify--message "Operation canceled"))

(defun neoment-account--clean (text)
  "Return TEXT with its control characters replaced by spaces."
  (replace-regexp-in-string "[[:cntrl:]\177\u0085\u2028\u2029]" " " text t t))

(defun neoment-account--ask (prompt)
  "Ask PROMPT with `y-or-n-p'.
Return t for yes, nil for no and the symbol `quit' for
\\[keyboard-quit]."
  (condition-case nil (and (y-or-n-p prompt) t) (quit 'quit)))

(defun neoment-account--confirm (prompt)
  "Ask PROMPT; \\[keyboard-quit] counts as no."
  (eq (neoment-account--ask prompt) t))

(defun neoment-account--disabled-p (capabilities name)
  "Return non-nil when CAPABILITIES says the capability NAME is disabled.
Only an explicit `enabled: false' counts; a missing entry does not."
  (let ((entry (and (listp capabilities) (alist-get name capabilities))))
    (and (listp entry) (eq (alist-get 'enabled entry) :false))))

(defun neoment-account--when-allowed (name refusal function)
  "Call FUNCTION from the command loop unless the capability NAME is disabled.
The server capabilities are read first.  When NAME has `enabled:
false', REFUSAL is shown and FUNCTION is not called.  When the
capabilities cannot be read, FUNCTION is called and the server is left
to refuse.  Nothing happens when the client changed meanwhile."
  (let ((client neoment--client))
    (neoment-api-capabilities
     (lambda (result)
       (when (eq client neoment--client)
         (if (neoment-account--disabled-p (plist-get result :ok) name)
             (neoment-notify--error refusal)
           (neoment--defer
            (lambda ()
              (when (eq client neoment--client)
                (funcall function))))))))))

;;;; Change password

(defun neoment-account--read-new-password ()
  "Read the new password twice and return it, or nil.
An empty first answer or \\[keyboard-quit] shows `Operation canceled',
two different answers show `The passwords do not match'; both return
nil.  The repeated answer is cleared once compared, and the first one
too when nil is returned."
  (let ((password (condition-case nil (read-passwd "New password: ") (quit nil))))
    (if (or (null password) (string-empty-p password))
        (progn (neoment-account--cancel) nil)
      (let ((repeat (condition-case nil
                        (read-passwd "Repeat the new password: ")
                      (quit nil))))
        (if (null repeat)
            (progn (clear-string password) (neoment-account--cancel) nil)
          (let ((same (string= password repeat)))
            (clear-string repeat)
            (if same
                password
              (clear-string password)
              (neoment-notify--error "The passwords do not match")
              nil)))))))

(defun neoment-account--change-password ()
  "Ask for the new password and send the change through UIA.
The new password is cleared when the change ends, or when the client
is reset first, since the change then never ends."
  (when-let* ((password (neoment-account--read-new-password)))
    (let ((logout (neoment-account--ask "Log out your other sessions? ")))
      (if (eq logout 'quit)
          (progn (clear-string password) (neoment-account--cancel))
        (let ((client neoment--client)
              (forget nil))
          (setq forget (lambda ()
                         (remove-hook 'neoment-client-reset-hook forget)
                         (clear-string password)))
          (add-hook 'neoment-client-reset-hook forget)
          (neoment-uia-request
           'post "/_matrix/client/v3/account/password"
           `((new_password . ,password)
             (logout_devices . ,(if logout t :false)))
           (lambda (result)
             (funcall forget)
             (when (eq client neoment--client)
               (let ((err (plist-get result :error)))
                 (cond
                  ((plist-get err :canceled) (neoment-account--cancel))
                  (err (neoment-notify--error
                        (concat "Could not change the password: "
                                (neoment-http-error-message err))))
                  (t (neoment-notify--message "Password changed"))))))))))))

;;;###autoload
(defun neoment-account-change-password ()
  "Change the password of the account.
The new password is read twice, then the current one is asked to
confirm the change.  For an account that logged in with OAuth, the
account management page of the server opens instead."
  (interactive)
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((neoment-auth-oauth-session-p)
    (neoment-auth-open-account-page neoment-account--profile-actions nil
                                    "change your password"))
   (t
    (neoment-account--when-allowed
     'm.change_password
     "The server does not allow changing the password here"
     #'neoment-account--change-password))))

;;;; Deactivate

(defun neoment-account--deactivate (erase)
  "Deactivate the account through UIA, erasing the messages when ERASE.
Sync is paused while the request is in flight and resumed when it
fails, if it was running before.  A failure is not shown when the
client changed meanwhile."
  (let ((client neoment--client)
        (was-running neoment-sync--running))
    (neoment-sync-stop t)
    (neoment-uia-request
     'post "/_matrix/client/v3/account/deactivate"
     `((erase . ,(if erase t :false)))
     (lambda (result)
       (let ((err (plist-get result :error)))
         (if (null err)
             (progn
               (neoment-auth-end-local-session client)
               (neoment-notify--message "Account deactivated"))
           ;; When the client changed, the session ended meanwhile
           ;; (it expired, for instance) and its message stays shown.
           (when (eq client neoment--client)
             (when was-running
               (neoment-sync-start t))
             (if (plist-get err :canceled)
                 (neoment-account--cancel)
               (neoment-notify--error
                (concat "Could not deactivate the account: "
                        (neoment-http-error-message err)))))))))))

;;;###autoload
(defun neoment-account-deactivate ()
  "Deactivate the account, after two confirmations.
The account cannot be used again and its user ID cannot be registered
again.  For an account that logged in with OAuth, the account
management page of the server opens instead."
  (interactive)
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((neoment-auth-oauth-session-p)
    (neoment-auth-open-account-page neoment-account--deactivate-actions nil
                                    "deactivate your account"))
   (t
    (let ((user (neoment-user-id)))
      (if (not (condition-case nil
                   (yes-or-no-p
                    (format (concat "Deactivate %s?  It cannot be reactivated and"
                                    " its user ID cannot be registered again. ")
                            user))
                 (quit nil)))
          (neoment-account--cancel)
        (let ((typed (condition-case nil
                         (read-string (format "Type your user ID (%s) to confirm: "
                                              user))
                       (quit nil))))
          (if (not (and typed (equal (string-trim typed) user)))
              (neoment-account--cancel)
            (let ((erase (neoment-account--ask
                          "Erase your messages for future users too? ")))
              (if (eq erase 'quit)
                  (neoment-account--cancel)
                (neoment-account--deactivate erase))))))))))

;;;; Email addresses buffer

(defvar-local neoment-account--threepids nil
  "Third-party IDs listed in the buffer, as returned by the server.")

(defvar-local neoment-account--load 0
  "Number of the latest load of the buffer.
A response whose load number differs from it was superseded and is
dropped.")

(defvar-local neoment-account--loading nil
  "Non-nil while a load of the buffer is in flight.")

(defvar-local neoment-account--failed nil
  "Line shown in place of the addresses after a failed load, or nil.")

(defvar-local neoment-account--oauth nil
  "Non-nil when the last load found an OAuth session.")

(defun neoment-account--threepid-label (medium)
  "Return the kind of the third-party ID MEDIUM shown to the user."
  (pcase medium
    ("email" "Email")
    ("msisdn" "Phone")
    (_ (neoment-account--clean medium))))

(defun neoment-account-emails-render (threepids)
  "Return the text listing THREEPIDS, one per line.
Each line carries (MEDIUM . ADDRESS) in its `neoment-threepid'
property."
  (if (null threepids)
      "No email addresses"
    (let ((width (apply #'max 0 (mapcar (lambda (tp)
                                          (string-width
                                           (neoment-account--threepid-label
                                            (alist-get 'medium tp))))
                                        threepids))))
      (mapconcat
       (lambda (tp)
         (let ((medium (alist-get 'medium tp))
               (address (alist-get 'address tp)))
           (propertize
            (concat (truncate-string-to-width
                     (neoment-account--threepid-label medium) width nil ?\s)
                    "  "
                    (neoment-account--clean address)
                    (if (equal medium "email")
                        ""
                      (concat "  " (propertize "(cannot be changed here)"
                                               'face 'neoment-comment))))
            'neoment-threepid (cons medium address))))
       threepids "\n"))))

(defun neoment-account--emails-header ()
  "Return the header line of the email addresses buffer."
  "[a] add [d] remove [o] account page [g] refresh")

(defun neoment-account--emails-render-buffer ()
  "Render the email addresses buffer, keeping point on the same address."
  (let ((window (get-buffer-window (current-buffer) t)))
    (when window (goto-char (window-point window)))
    (let ((key (get-text-property (line-beginning-position) 'neoment-threepid))
          (text (cond
                 (neoment-account--failed neoment-account--failed)
                 (neoment-account--oauth
                  "Email addresses are managed on the account page; press o to open it")
                 ((and neoment-account--loading (null neoment-account--threepids))
                  "Loading…")
                 (t (concat (neoment-account-emails-render neoment-account--threepids)
                            (if neoment-account--loading "\nLoading…" ""))))))
      (neoment-ui-replace-text text 'neoment-threepid #'identity key
                               (line-number-at-pos)))
    (when window (set-window-point window (point)))
    (force-mode-line-update)))

(defun neoment-account--emails-handle (buffer load result)
  "Handle the RESULT of the load LOAD of BUFFER.
Nothing is done when LOAD is no longer the latest load of BUFFER, or
BUFFER was killed."
  (when (neoment-ui-load-current-p buffer 'neoment-account--load load)
    (with-current-buffer buffer
      (setq neoment-account--loading nil)
      (if-let* ((err (plist-get result :error)))
          (setq neoment-account--threepids nil
                neoment-account--failed
                (format "Could not load email addresses: %s; press g to try again"
                        (neoment-http-error-message err)))
        (let ((listed (alist-get 'threepids (plist-get result :ok))))
          (setq neoment-account--threepids
                (seq-filter (lambda (tp)
                              (and (consp tp)
                                   (stringp (alist-get 'medium tp))
                                   (stringp (alist-get 'address tp))))
                            (and (listp listed) listed))
                neoment-account--failed nil)))
      (neoment-account--emails-render-buffer))))

(defun neoment-account--emails-reload (buffer)
  "Start a new load of the email addresses BUFFER.
Not logged in, the buffer shows `Not logged in'; on an OAuth session
it points to the account page.  Neither sends a request."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (let ((load (cl-incf neoment-account--load)))
        (setq neoment-account--oauth nil)
        (cond
         ((not (neoment-logged-in-p))
          (setq neoment-account--threepids nil
                neoment-account--loading nil
                neoment-account--failed "Not logged in"))
         ((neoment-auth-oauth-session-p)
          (setq neoment-account--threepids nil
                neoment-account--loading nil
                neoment-account--failed nil
                neoment-account--oauth t))
         (t
          (setq neoment-account--loading t
                neoment-account--failed nil)
          (neoment-api-account-3pids
           (lambda (result) (neoment-account--emails-handle buffer load result)))))
        (neoment-account--emails-render-buffer)))))

(defun neoment-account--emails-clear-state ()
  "Forget the addresses of the previous account, if the buffer is open.
Replies to earlier loads are ignored and the buffer shows `Not logged
in', so no key can act on the addresses of another account."
  (when-let* ((buffer (get-buffer neoment-account-emails-buffer-name)))
    (with-current-buffer buffer
      (when (derived-mode-p 'neoment-account-emails-mode)
        (cl-incf neoment-account--load)
        (setq neoment-account--threepids nil
              neoment-account--loading nil
              neoment-account--oauth nil
              neoment-account--failed "Not logged in")
        (neoment-account--emails-render-buffer)))))

(add-hook 'neoment-client-reset-hook #'neoment-account--emails-clear-state)

(defun neoment-account--ensure-emails-buffer ()
  "Signal a user error unless the current buffer is the emails buffer."
  (unless (derived-mode-p 'neoment-account-emails-mode)
    (user-error "Not in the email addresses buffer")))

(defun neoment-account--open-emails-page ()
  "Open the account page where the email addresses are managed."
  (neoment-auth-open-account-page neoment-account--profile-actions nil
                                  "manage your email addresses"
                                  :hint ", then press g to refresh"))

(defun neoment-account-emails-refresh ()
  "Load the email addresses of the account again."
  (interactive)
  (neoment-account--ensure-emails-buffer)
  (neoment-account--emails-reload (current-buffer)))

;;;; Adding and removing email addresses

(defun neoment-account--add-email (buffer client secret sid address)
  "Add ADDRESS, validated in the session SID with SECRET, through UIA.
BUFFER is reloaded on success.  On failure the user may try again with
the same SECRET and SID, unless CLIENT is no longer the current
client."
  (neoment-uia-request
   'post "/_matrix/client/v3/account/3pid/add"
   `((client_secret . ,secret) (sid . ,sid))
   (lambda (result)
     (let ((err (plist-get result :error)))
       (cond
        ((plist-get err :canceled) (neoment-account--cancel))
        (err
         (let ((failure (format "Could not add %s: %s"
                                address (neoment-http-error-message err))))
           ;; The prompt hides the echo area, so it repeats the failure;
           ;; the message stays in *Messages*.
           (neoment-notify--error failure)
           (neoment--defer
            (lambda ()
              (when (and (eq client neoment--client)
                         (neoment-account--confirm
                          (concat failure ".  Try again? ")))
                (neoment-account--add-email buffer client secret sid address))))))
        (t
         (neoment-notify--message (format "Email %s added" address))
         (neoment-account--emails-reload buffer)))))))

(defun neoment-account--request-email-token (buffer address)
  "Send the validation link to ADDRESS, then add it once confirmed.
BUFFER is the email addresses buffer."
  (let ((client neoment--client)
        (secret (neoment-api-uuid)))
    (neoment-api-request-email-token
     secret address 1
     (lambda (result)
       (when (eq client neoment--client)
         (let* ((err (plist-get result :error))
                (sid (and (not err) (alist-get 'sid (plist-get result :ok)))))
           (cond
            (err (neoment-notify--error
                  (concat "Could not send the validation email: "
                          (neoment-http-error-message err))))
            ((not (stringp sid))
             (neoment-notify--error
              "Could not send the validation email: No session id in the answer"))
            (t
             (neoment--defer
              (lambda ()
                (when (eq client neoment--client)
                  (if (neoment-account--confirm
                       (format (concat "Click the link sent to %s, then confirm"
                                       " here.  Finished validating the email? ")
                               address))
                      (neoment-account--add-email buffer client secret sid address)
                    (neoment-account--cancel)))))))))))))

(defun neoment-account--read-email (buffer)
  "Read the email address to add and send its validation link.
BUFFER is the email addresses buffer."
  (let ((address (condition-case nil
                     (string-trim (read-string "Email address to add: "))
                   (quit nil))))
    (cond
     ((or (null address) (string-empty-p address)) (neoment-account--cancel))
     ((not (string-search "@" address))
      (neoment-notify--error (concat "Not an email address: " address)))
     (t (neoment-account--request-email-token buffer address)))))

(defun neoment-account-emails-add ()
  "Add an email address to the account.
A validation link is sent to the address; once it was clicked, the
address is added after the current password is asked."
  (interactive)
  (neoment-account--ensure-emails-buffer)
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((neoment-auth-oauth-session-p) (neoment-account--open-emails-page))
   (t
    (let ((buffer (current-buffer)))
      (neoment-account--when-allowed
       'm.3pid_changes
       "The server does not allow changing email addresses here"
       (lambda () (neoment-account--read-email buffer)))))))

(defun neoment-account--remove-email (buffer medium address)
  "Remove ADDRESS of MEDIUM from the account and reload BUFFER.
A failure is not shown when the client changed meanwhile."
  (let ((shown (neoment-account--clean address))
        (client neoment--client))
    (neoment-api-delete-3pid
     medium address
     (lambda (result)
       (if-let* ((err (plist-get result :error)))
           (when (eq client neoment--client)
             (neoment-notify--error
              (format "Could not remove %s: %s" shown (neoment-http-error-message err))))
         (neoment-notify--message (format "Email %s removed" shown))
         (neoment-account--emails-reload buffer))))))

(defun neoment-account-emails-remove ()
  "Remove the email address on the current line, after confirmation."
  (interactive)
  (neoment-account--ensure-emails-buffer)
  (let ((threepid (get-text-property (line-beginning-position) 'neoment-threepid)))
    (cond
     ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
     ((neoment-auth-oauth-session-p) (neoment-account--open-emails-page))
     ((null threepid) (neoment-notify--error "No email address on this line"))
     ((equal (car threepid) "msisdn")
      (neoment-notify--error "Phone numbers cannot be changed here"))
     ((not (equal (car threepid) "email"))
      (neoment-notify--error "This address cannot be changed here"))
     (t
      (let ((buffer (current-buffer))
            (address (cdr threepid)))
        (neoment-account--when-allowed
         'm.3pid_changes
         "The server does not allow changing email addresses here"
         (lambda ()
           (if (neoment-account--confirm
                (format "Remove the email %s? " (neoment-account--clean address)))
               (neoment-account--remove-email buffer "email" address)
             (neoment-account--cancel)))))))))

(defun neoment-account-emails-open-page ()
  "Open the account page where the email addresses are managed.
It is only used by accounts that log in with OAuth."
  (interactive)
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((neoment-auth-oauth-session-p) (neoment-account--open-emails-page))
   (t (neoment-notify--error neoment-account--not-oauth))))

;;;; Buffer

(defvar-keymap neoment-account-emails-mode-map
  :doc "Keymap of `neoment-account-emails-mode'."
  :parent special-mode-map
  "a" #'neoment-account-emails-add
  "d" #'neoment-account-emails-remove
  "o" #'neoment-account-emails-open-page
  "g" #'neoment-account-emails-refresh
  "q" #'quit-window
  "n" #'next-line
  "p" #'previous-line
  "?" #'describe-mode)

(define-derived-mode neoment-account-emails-mode special-mode "Neoment Emails"
  "Major mode for the email addresses of the account.

\\{neoment-account-emails-mode-map}"
  (setq-local buffer-undo-list t
              truncate-lines t
              revert-buffer-function (lambda (&rest _) (neoment-account-emails-refresh))
              header-line-format '(:eval (neoment-account--emails-header)))
  (hl-line-mode 1))

;;;###autoload
(defun neoment-account-emails ()
  "List the email addresses of the account.
The buffer opens next to the room list and is always reloaded.  From
it, email addresses can be added and removed."
  (interactive)
  (if (not (neoment-logged-in-p))
      (progn (neoment-notify--error "Not logged in") nil)
    (let ((buffer (get-buffer-create neoment-account-emails-buffer-name)))
      (with-current-buffer buffer
        (unless (derived-mode-p 'neoment-account-emails-mode)
          (neoment-account-emails-mode)))
      (select-window (neoment-rooms-target-window))
      (switch-to-buffer buffer)
      (neoment-account--emails-reload buffer)
      buffer)))

;;;; Account page and menu

;;;###autoload
(defun neoment-account-open-page ()
  "Open the account management page of the server.
It is only used by accounts that log in with OAuth."
  (interactive)
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((neoment-auth-oauth-session-p)
    (neoment-auth-open-account-page nil nil "manage your account"))
   (t (neoment-notify--error neoment-account--not-oauth))))

;;;###autoload (autoload 'neoment-account-menu "neoment-account" nil t)
(transient-define-prefix neoment-account-menu ()
  "Menu of the account commands."
  ["Account"
   ("p" "Change password" neoment-account-change-password)
   ("e" "Email addresses" neoment-account-emails)
   ("o" "Account page" neoment-account-open-page :if neoment-auth-oauth-session-p)
   ("X" "Deactivate account" neoment-account-deactivate)])

(provide 'neoment-account)
;;; neoment-account.el ends here
