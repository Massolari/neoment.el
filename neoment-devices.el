;;; neoment-devices.el --- Sessions of the account  -*- lexical-binding: t; -*-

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

;; A buffer listing the sessions (devices) logged in to the account,
;; one per line, from which they can be renamed and logged out.
;; Logging out other sessions goes through User-Interactive Auth
;; (`neoment-uia'); for an account that logged in with OAuth, the
;; account management page of the server is opened instead.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-auth)
(require 'neoment-uia)
(require 'neoment-rooms)

(defconst neoment-devices-buffer-name "*neoment: sessions*"
  "Name of the sessions buffer.")

(defconst neoment-devices--no-session "No session on this line"
  "Message shown when no session is on the current line.")

(defconst neoment-devices--name-width 30
  "Maximum width of the name column.")

(defvar-local neoment-devices--devices nil
  "Sessions listed in the buffer, as returned by the server.")

(defvar-local neoment-devices--marked nil
  "Device ids of the marked sessions.")

(defvar-local neoment-devices--load 0
  "Number of the latest load of the buffer.
A response whose load number differs from it was superseded and is
dropped.")

(defvar-local neoment-devices--loading nil
  "Non-nil while a load of the buffer is in flight.")

(defvar-local neoment-devices--failed nil
  "Line shown in place of the sessions after a failed load, or nil.")

;;;; Rendering

(defun neoment-devices--clean (text)
  "Return TEXT with its control characters replaced by spaces.
Server-provided text goes through it before it is shown, so a newline
in it cannot break the one line per session layout."
  (replace-regexp-in-string "[[:cntrl:]\177\u0085\u2028\u2029]" " " text t t))

(defun neoment-devices--id (device)
  "Return the device id of DEVICE."
  (alist-get 'device_id device))

(defun neoment-devices--name (device)
  "Return the display name of DEVICE, cleaned, or nil when it has none."
  (let ((name (alist-get 'display_name device)))
    (and (stringp name)
         (let ((clean (neoment-devices--clean name)))
           (and (not (string-empty-p (string-trim clean))) clean)))))

(defun neoment-devices--last-seen (device)
  "Return the last seen time of DEVICE in milliseconds, or nil."
  (let ((ts (alist-get 'last_seen_ts device)))
    (and (numberp ts) ts)))

(defun neoment-devices--label (device)
  "Return the name of DEVICE shown to the user."
  (or (neoment-devices--name device) "Unnamed session"))

(defun neoment-devices--newer-p (a b)
  "Return non-nil when the session A comes before B.
The most recently seen comes first, never seen ones last, and ties are
ordered by device id."
  (let ((ta (neoment-devices--last-seen a))
        (tb (neoment-devices--last-seen b)))
    (cond ((and ta tb (/= ta tb)) (> ta tb))
          ((and ta (not tb)) t)
          ((and tb (not ta)) nil)
          (t (string< (neoment-devices--id a) (neoment-devices--id b))))))

(defun neoment-devices-sort (devices current-id)
  "Return DEVICES in display order.
The session CURRENT-ID comes first, then the others by last seen time,
newest first."
  (let ((current (seq-filter (lambda (d) (equal (neoment-devices--id d) current-id))
                             devices))
        (others (seq-remove (lambda (d) (equal (neoment-devices--id d) current-id))
                            devices)))
    (append current (sort (copy-sequence others) #'neoment-devices--newer-p))))

(defun neoment-devices--format-time (ms)
  "Return the time MS (milliseconds) as local YYYY-MM-DD HH:MM, or never."
  (if ms
      (format-time-string "%Y-%m-%d %H:%M" (seconds-to-time (/ ms 1000.0)))
    "never"))

(defun neoment-devices-render (devices current-id marked)
  "Return the text listing DEVICES, one session per line.
CURRENT-ID is the device id of this session and MARKED the list of
marked device ids.  Each line carries the device id in its
`neoment-device' property."
  (if (null devices)
      "No sessions"
    (let* ((sorted (neoment-devices-sort devices current-id))
           (name-width (min neoment-devices--name-width
                            (apply #'max 0 (mapcar (lambda (d)
                                                     (string-width
                                                      (neoment-devices--label d)))
                                                   sorted))))
           (id-width (apply #'max 0 (mapcar (lambda (d)
                                              (string-width
                                               (neoment-devices--clean
                                                (neoment-devices--id d))))
                                            sorted))))
      (mapconcat
       (lambda (device)
         (let* ((id (neoment-devices--id device))
                (ip (alist-get 'last_seen_ip device))
                (ip (if (and (stringp ip) (not (string-empty-p ip)))
                        (neoment-devices--clean ip)
                      "-")))
           (propertize
            (concat (if (member id marked) "*" " ")
                    " "
                    (truncate-string-to-width (neoment-devices--label device)
                                              name-width nil ?\s "…")
                    "  "
                    (propertize (truncate-string-to-width
                                 (neoment-devices--clean id) id-width nil ?\s)
                                'face 'neoment-comment)
                    "  "
                    (truncate-string-to-width
                     (neoment-devices--format-time
                      (neoment-devices--last-seen device))
                     16 nil ?\s)
                    "  "
                    (propertize ip 'face 'neoment-comment)
                    (if (equal id current-id)
                        (concat "  " (propertize "(this session)" 'face 'neoment-sync-ok))
                      ""))
            'neoment-device id)))
       sorted "\n"))))

(defun neoment-devices--count (n)
  "Return \"N sessions\", singular for one."
  (format "%d session%s" n (if (= n 1) "" "s")))

(defun neoment-devices--header ()
  "Return the header line of the sessions buffer.
The number of sessions is left out until a load succeeded."
  (concat (if (or neoment-devices--failed
                  (and neoment-devices--loading (null neoment-devices--devices)))
              ""
            (concat (neoment-devices--count (length neoment-devices--devices)) " — "))
          "[r] rename [d] log out [m] mark [u] unmark [x] log out marked [g] refresh"))

(defun neoment-devices--current-id ()
  "Return the device id of this session, or nil."
  (and neoment--client (neoment-client-device-id neoment--client)))

(defun neoment-devices--render-buffer (&optional line)
  "Render the sessions buffer, keeping point on the same session.
When the session at point is no longer listed, point goes to LINE, or
to the same line number when LINE is nil."
  (let ((window (get-buffer-window (current-buffer) t)))
    (when window (goto-char (window-point window)))
    (let ((id (get-text-property (line-beginning-position) 'neoment-device))
          (text (cond
                 (neoment-devices--failed neoment-devices--failed)
                 ((and neoment-devices--loading (null neoment-devices--devices))
                  "Loading…")
                 (t (concat (neoment-devices-render neoment-devices--devices
                                                    (neoment-devices--current-id)
                                                    neoment-devices--marked)
                            (if neoment-devices--loading "\nLoading…" ""))))))
      (neoment-ui-replace-text text 'neoment-device #'identity id
                               (or line (line-number-at-pos))))
    (when window (set-window-point window (point)))
    (force-mode-line-update)))

;;;; Loads

(defun neoment-devices--handle (buffer load result)
  "Handle the RESULT of the load LOAD of BUFFER.
Nothing is done when LOAD is no longer the latest load of BUFFER, or
BUFFER was killed."
  (when (neoment-ui-load-current-p buffer 'neoment-devices--load load)
    (with-current-buffer buffer
      (setq neoment-devices--loading nil)
      (if-let* ((err (plist-get result :error)))
          (setq neoment-devices--devices nil
                neoment-devices--failed
                (format "Could not load sessions: %s; press g to try again"
                        (neoment-http-error-message err)))
        (let* ((listed (alist-get 'devices (plist-get result :ok)))
               (devices (seq-filter (lambda (d)
                                      (and (consp d)
                                           (stringp (neoment-devices--id d))))
                                    (and (listp listed) listed)))
               (ids (mapcar #'neoment-devices--id devices)))
          (setq neoment-devices--devices devices
                neoment-devices--failed nil
                neoment-devices--marked
                (seq-filter (lambda (id) (member id ids)) neoment-devices--marked))))
      (neoment-devices--render-buffer))))

(defun neoment-devices--reload (buffer)
  "Start a new load of the sessions BUFFER.
Not logged in, the buffer shows `Not logged in' and nothing is sent."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (let ((load (cl-incf neoment-devices--load)))
        (if (not (neoment-logged-in-p))
            (setq neoment-devices--devices nil
                  neoment-devices--marked nil
                  neoment-devices--loading nil
                  neoment-devices--failed "Not logged in")
          (setq neoment-devices--loading t
                neoment-devices--failed nil)
          (neoment-api-devices
           (lambda (result) (neoment-devices--handle buffer load result))))
        (neoment-devices--render-buffer)))))

(defun neoment-devices--clear-state ()
  "Forget the sessions of the previous account, if the buffer is open.
The listed sessions and marks are dropped, replies to earlier loads are
ignored and the buffer shows `Not logged in', so no key can act on the
device ids of another account."
  (when-let* ((buffer (get-buffer neoment-devices-buffer-name)))
    (with-current-buffer buffer
      (when (derived-mode-p 'neoment-devices-mode)
        (cl-incf neoment-devices--load)
        (setq neoment-devices--devices nil
              neoment-devices--marked nil
              neoment-devices--loading nil
              neoment-devices--failed "Not logged in")
        (neoment-devices--render-buffer)))))

(add-hook 'neoment-client-reset-hook #'neoment-devices--clear-state)

(defun neoment-devices--ensure-buffer ()
  "Signal a user error unless the current buffer is the sessions buffer."
  (unless (derived-mode-p 'neoment-devices-mode)
    (user-error "Not in the sessions buffer")))

(defun neoment-devices-refresh ()
  "Load the sessions of the account again."
  (interactive)
  (neoment-devices--ensure-buffer)
  (neoment-devices--reload (current-buffer)))

;;;; Helpers

(defun neoment-devices--device-at-point ()
  "Return the session on the current line, or nil."
  (when-let* ((id (get-text-property (line-beginning-position) 'neoment-device)))
    (seq-find (lambda (d) (equal (neoment-devices--id d) id))
              neoment-devices--devices)))

(defun neoment-devices--current-p (device)
  "Return non-nil when DEVICE is this session."
  (equal (neoment-devices--id device) (neoment-devices--current-id)))

(defun neoment-devices--oauth-p ()
  "Return non-nil when this session logged in with OAuth."
  (and neoment--client
       (equal (plist-get (neoment-client-refresh neoment--client) :kind) "oauth")))

(defun neoment-devices--confirm (prompt)
  "Ask PROMPT; \\[keyboard-quit] counts as no."
  (condition-case nil (y-or-n-p prompt) (quit nil)))

(defun neoment-devices--cancel ()
  "Show that the operation was canceled."
  (neoment-notify--message "Operation canceled"))

;;;; Account page

(defun neoment-devices--browse (url what)
  "Open URL in the browser and tell the user to WHAT there.
WHAT is a phrase such as \"log out the session\".  Over SSH, or when
the browser cannot be opened, the URL is shown instead."
  (if (neoment-auth-remote-session-p)
      (neoment-notify--message
       (format "Open this URL in your browser to %s:\n%s" what url))
    (condition-case err
        (progn (browse-url url)
               (neoment-notify--message
                (format "%s on the page that opened, then press g to refresh"
                        (concat (upcase (substring what 0 1)) (substring what 1)))))
      (error
       (neoment-notify--message
        (format "Could not open the browser (%s). Open this URL to %s:\n%s"
                (error-message-string err) what url)
        'warn)))))

(defconst neoment-devices--delete-actions
  '(("org.matrix.device_delete" . t) ("org.matrix.session_end" . t))
  "Account page actions that log out one session, preferred first.
Each element is (ACTION . WITH-DEVICE-ID).  The stable names of the
Matrix spec come before the unstable MSC4191 ones.")

(defconst neoment-devices--list-actions
  '(("org.matrix.devices_list") ("org.matrix.sessions_list"))
  "Account page actions that list the sessions, preferred first.")

(defconst neoment-devices--view-actions
  (append '(("org.matrix.device_view" . t) ("org.matrix.session_view" . t))
          neoment-devices--list-actions)
  "Account page actions that show one session, preferred first.
The list actions are the fallback.")

(defun neoment-devices--account-page-url (info candidates device-id)
  "Return the account page URL of INFO for the first supported action.
CANDIDATES is a list of (ACTION . WITH-DEVICE-ID); the first ACTION
of CANDIDATES that the :actions of INFO lists is added, with DEVICE-ID
when WITH-DEVICE-ID is non-nil.  When none is listed the bare :uri is
returned."
  (let ((uri (plist-get info :uri))
        (candidate (seq-find (lambda (c) (member (car c) (plist-get info :actions)))
                             candidates)))
    (if candidate
        (neoment-auth-account-management-url
         uri (car candidate) (and (cdr candidate) device-id))
      uri)))

(defun neoment-devices--open-account-page (candidates device-id what)
  "Open the account management page for DEVICE-ID.
CANDIDATES and DEVICE-ID are passed to
`neoment-devices--account-page-url'.  WHAT is passed to
`neoment-devices--browse'."
  (let ((client neoment--client))
    (neoment-auth-get-account-management
     (neoment-client-homeserver client)
     (lambda (info)
       (when (eq client neoment--client)
         (cond
          ((plist-get info :error)
           (neoment-notify--error
            (concat "Could not reach the server: " (plist-get info :error))))
          ((null info)
           (neoment-notify--error "The server did not say where to manage sessions"))
          (t
           (neoment-devices--browse
            (neoment-devices--account-page-url info candidates device-id)
            what))))))))

;;;; Commands

(defun neoment-devices-mark ()
  "Mark the session on the current line and move to the next line."
  (interactive)
  (neoment-devices--ensure-buffer)
  (let ((device (neoment-devices--device-at-point)))
    (cond
     ((null device) (neoment-notify--error neoment-devices--no-session))
     ((neoment-devices--current-p device)
      (neoment-notify--error "The current session cannot be marked"))
     (t
      (let ((id (neoment-devices--id device)))
        (unless (member id neoment-devices--marked)
          (setq neoment-devices--marked
                (append neoment-devices--marked (list id)))))
      (neoment-devices--render-buffer)
      (forward-line 1)))))

(defun neoment-devices-unmark ()
  "Unmark the session on the current line and move to the next line."
  (interactive)
  (neoment-devices--ensure-buffer)
  (let ((device (neoment-devices--device-at-point)))
    (if (null device)
        (neoment-notify--error neoment-devices--no-session)
      (setq neoment-devices--marked
            (delete (neoment-devices--id device) neoment-devices--marked))
      (neoment-devices--render-buffer)
      (forward-line 1))))

(defun neoment-devices-rename ()
  "Rename the session on the current line."
  (interactive)
  (neoment-devices--ensure-buffer)
  (let ((device (neoment-devices--device-at-point)))
    (if (null device)
        (neoment-notify--error neoment-devices--no-session)
      (let* ((id (neoment-devices--id device))
             (name (string-trim
                    (read-string (format "New name for %s: "
                                         (neoment-devices--clean id))
                                 (neoment-devices--name device)))))
        (if (string-empty-p name)
            (neoment-devices--cancel)
          (let ((buffer (current-buffer))
                (oauth (neoment-devices--oauth-p))
                (client neoment--client))
            (neoment-api-rename-device
             id name
             (lambda (result)
               (if-let* ((err (plist-get result :error)))
                   (progn
                     (neoment-notify--error
                      (concat "Could not rename the session: "
                              (neoment-http-error-message err)))
                     (when oauth
                       (neoment--defer
                        (lambda ()
                          (when (and (eq client neoment--client)
                                     (neoment-devices--confirm "Open the account page? "))
                            (neoment-devices--open-account-page
                             neoment-devices--view-actions id "rename the session"))))))
                 (neoment-notify--message "Session renamed")
                 (neoment-devices--reload buffer))))))))))

(defun neoment-devices--delete (ids success failure)
  "Log out the sessions IDS through User-Interactive Auth.
SUCCESS is the message shown when it worked, FAILURE the prefix of the
error message."
  (let ((buffer (current-buffer)))
    (neoment-uia-request
     'post "/_matrix/client/v3/delete_devices"
     `((devices . ,(vconcat ids)))
     (lambda (result)
       (let ((err (plist-get result :error)))
         (cond
          ((plist-get err :canceled) (neoment-devices--cancel))
          (err (neoment-notify--error
                (concat failure (neoment-http-error-message err))))
          (t
           (neoment-notify--message success)
           (when (buffer-live-p buffer)
             (with-current-buffer buffer
               (setq neoment-devices--marked
                     (seq-difference neoment-devices--marked ids))))
           (neoment-devices--reload buffer))))))))

(defun neoment-devices-delete ()
  "Log out the session on the current line, after confirmation.
The current session is logged out with `neoment-logout' instead."
  (interactive)
  (neoment-devices--ensure-buffer)
  (let ((device (neoment-devices--device-at-point)))
    (cond
     ((null device) (neoment-notify--error neoment-devices--no-session))
     ((neoment-devices--current-p device)
      (neoment-notify--error
       "This is the current session; use neoment-logout to log it out"))
     ((not (neoment-devices--confirm
            (format "Log out the session %s (%s)? "
                    (neoment-devices--label device)
                    (neoment-devices--clean (neoment-devices--id device)))))
      (neoment-devices--cancel))
     ((neoment-devices--oauth-p)
      (neoment-devices--open-account-page
       neoment-devices--delete-actions (neoment-devices--id device)
       "log out the session"))
     (t
      (neoment-devices--delete (list (neoment-devices--id device))
                               "Session logged out"
                               "Could not log out the session: ")))))

(defun neoment-devices-delete-marked ()
  "Log out every marked session, after one confirmation."
  (interactive)
  (neoment-devices--ensure-buffer)
  (let* ((current (neoment-devices--current-id))
         (ids (mapcar #'neoment-devices--id
                      (seq-filter (lambda (d)
                                    (and (member (neoment-devices--id d)
                                                 neoment-devices--marked)
                                         (not (equal (neoment-devices--id d) current))))
                                  (neoment-devices-sort neoment-devices--devices
                                                        current))))
         (count (neoment-devices--count (length ids))))
    (cond
     ((null ids) (neoment-notify--error "No sessions marked"))
     ((not (neoment-devices--confirm (format "Log out %s? " count)))
      (neoment-devices--cancel))
     ((neoment-devices--oauth-p)
      (neoment-devices--open-account-page
       neoment-devices--list-actions nil "log out the sessions"))
     (t
      (neoment-devices--delete ids (concat count " logged out")
                               "Could not log out the sessions: ")))))

;;;; Buffer

(defvar-keymap neoment-devices-mode-map
  :doc "Keymap of `neoment-devices-mode'."
  :parent special-mode-map
  "r" #'neoment-devices-rename
  "d" #'neoment-devices-delete
  "m" #'neoment-devices-mark
  "u" #'neoment-devices-unmark
  "x" #'neoment-devices-delete-marked
  "g" #'neoment-devices-refresh
  "q" #'quit-window
  "n" #'next-line
  "p" #'previous-line
  "?" #'describe-mode)

(define-derived-mode neoment-devices-mode special-mode "Neoment Sessions"
  "Major mode for the sessions of the account.

\\{neoment-devices-mode-map}"
  (setq-local buffer-undo-list t
              truncate-lines t
              revert-buffer-function (lambda (&rest _) (neoment-devices-refresh))
              header-line-format '(:eval (neoment-devices--header)))
  (hl-line-mode 1))

;;;###autoload
(defun neoment-devices ()
  "List the sessions logged in to the account.
The buffer opens next to the room list and is always reloaded.  From
it, sessions can be renamed and logged out."
  (interactive)
  (if (not (neoment-logged-in-p))
      (progn (neoment-notify--error "Not logged in") nil)
    (let ((buffer (get-buffer-create neoment-devices-buffer-name)))
      (with-current-buffer buffer
        (unless (derived-mode-p 'neoment-devices-mode)
          (neoment-devices-mode)))
      (select-window (neoment-rooms-target-window))
      (switch-to-buffer buffer)
      (neoment-devices--reload buffer)
      buffer)))

(provide 'neoment-devices)
;;; neoment-devices.el ends here
