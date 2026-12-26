;;; neoment-auth.el --- Login flows for Neoment  -*- lexical-binding: t; -*-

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

;; Homeserver discovery, login method detection and selection, the
;; password login, the login result, session expiry and logout.  The
;; OAuth device code and SSO flows live in `neoment-oauth' and
;; `neoment-sso'.
;;
;; Every login attempt bumps `neoment--login-generation'.  Callbacks of
;; older attempts check the generation and do nothing.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'url-util)
(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-crypto)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-storage)

(declare-function neoment-sync-start "neoment-sync")
(declare-function neoment-sync-stop "neoment-sync")
(declare-function neoment-rooms-open "neoment-rooms")
(declare-function neoment-oauth-device-login "neoment-oauth")
(declare-function neoment-oauth-revoke "neoment-oauth")
(declare-function neoment-sso-login "neoment-sso")

(defconst neoment-auth-device-code-grant
  "urn:ietf:params:oauth:grant-type:device_code"
  "The OAuth 2.0 device code grant type.")

(defconst neoment-auth-method-order '(oauth_device password sso)
  "Login methods, in order of preference.")

(defconst neoment-auth-method-labels
  '((password . "Password")
    (sso . "Single Sign-On (browser)")
    (oauth_device . "OAuth (device code)"))
  "Labels of the login methods.")

(defvar neoment--login-generation 0
  "Counter bumped by each login attempt.")

(defvar neoment-auth--cancel-functions nil
  "Functions that cancel the pending SSO listener or OAuth polling.")

;;;; Helpers

(defun neoment-auth-http-url-p (value)
  "Return non-nil when VALUE is an http(s) URL."
  (and (stringp value) (string-match-p "\\`https?://[^/]" value) t))

(defun neoment-auth-remote-session-p ()
  "Return non-nil when Emacs runs in an SSH session."
  (and (or (getenv "SSH_CONNECTION") (getenv "SSH_TTY")) t))

(defun neoment-auth-parse-server-name (input)
  "Parse the Matrix ID or server INPUT.
Return (SERVER . USER-ID), where USER-ID is nil unless INPUT is a full
Matrix ID, or nil when INPUT is empty or invalid."
  (let ((trimmed (string-trim (or input ""))))
    (cond
     ((string-empty-p trimmed) nil)
     ((string-prefix-p "@" trimmed)
      (when (string-match "\\`@[^:]+:\\(.+\\)\\'" trimmed)
        (cons (match-string 1 trimmed) trimmed)))
     ((string-match-p "[[:space:]]" trimmed) nil)
     (t (cons (replace-regexp-in-string "/+\\'" "" trimmed) nil)))))

(defun neoment-auth--homeserver-from-well-known (well-known)
  "Return the homeserver URL of WELL-KNOWN, or nil."
  (let ((base-url (neoment-json-get well-known 'm.homeserver 'base_url)))
    (when (neoment-auth-http-url-p base-url)
      (replace-regexp-in-string "/+\\'" "" base-url))))

(defun neoment-auth--current-p (generation)
  "Return non-nil when GENERATION is the current login attempt."
  (= generation neoment--login-generation))

(defun neoment-auth-cancel-pending ()
  "Cancel the pending SSO listener and OAuth polling."
  (let ((functions neoment-auth--cancel-functions))
    (setq neoment-auth--cancel-functions nil)
    (mapc #'funcall functions)))

(defun neoment-auth-add-cancel-function (function)
  "Call FUNCTION when the current login attempt is superseded."
  (push function neoment-auth--cancel-functions))

;;;; Discovery

(defun neoment-auth-discover (server-name callback)
  "Find the homeserver of SERVER-NAME and call CALLBACK with its URL.
Discovery never fails: it falls back to https://SERVER-NAME."
  (if (neoment-auth-http-url-p server-name)
      (funcall callback server-name)
    (let ((fallback (concat "https://" server-name))
          (hostname (replace-regexp-in-string ":[0-9]+\\'" "" server-name)))
      (neoment-http-request
       :url (concat "https://" hostname "/.well-known/matrix/client")
       :connect-timeout 5 :timeout 10
       :callback
       (lambda (result)
         (funcall callback
                  (or (and (plist-member result :ok)
                           (neoment-auth--homeserver-from-well-known
                            (plist-get result :ok)))
                      fallback)))))))

(defun neoment-auth-get-oauth-metadata (homeserver callback)
  "Fetch the OAuth metadata of HOMESERVER and call CALLBACK with it.
CALLBACK receives a plist, or nil when device code login is not
available."
  (neoment-http-request
   :url (concat homeserver "/_matrix/client/v1/auth_metadata")
   :connect-timeout 5 :timeout 10
   :callback
   (lambda (result)
     (let ((data (plist-get result :ok)))
       (funcall
        callback
        (when (and data
                   (member neoment-auth-device-code-grant
                           (alist-get 'grant_types_supported data))
                   (cl-every (lambda (field)
                               (neoment-auth-http-url-p (alist-get field data)))
                             '(issuer device_authorization_endpoint
                                      token_endpoint registration_endpoint)))
          (let ((revocation (alist-get 'revocation_endpoint data)))
            (list :issuer (alist-get 'issuer data)
                  :device-authorization-endpoint
                  (alist-get 'device_authorization_endpoint data)
                  :token-endpoint (alist-get 'token_endpoint data)
                  :registration-endpoint (alist-get 'registration_endpoint data)
                  :revocation-endpoint
                  (and (neoment-auth-http-url-p revocation) revocation)))))))))

(defun neoment-auth-get-account-management (homeserver callback)
  "Fetch where the account of HOMESERVER is managed.
CALLBACK receives (:uri URI :actions ACTIONS), URI being the http(s)
`account_management_uri' of the OAuth metadata and ACTIONS the list of
`account_management_actions_supported' strings; nil when the server
names no such page; or (:error MESSAGE) when the request failed."
  (neoment-http-request
   :url (concat homeserver "/_matrix/client/v1/auth_metadata")
   :connect-timeout 5 :timeout 10
   :callback
   (lambda (result)
     (if-let* ((err (plist-get result :error)))
         (funcall callback (list :error (neoment-http-error-message err)))
       (let* ((data (plist-get result :ok))
              (uri (and (listp data) (alist-get 'account_management_uri data)))
              (actions (and (listp data)
                            (alist-get 'account_management_actions_supported data))))
         (funcall callback
                  (and (neoment-auth-http-url-p uri)
                       (list :uri uri
                             :actions (and (listp actions)
                                           (seq-filter #'stringp actions))))))))))

(defun neoment-auth-account-management-url (uri action &optional device-id)
  "Return the account management URI with ACTION and DEVICE-ID added.
ACTION and DEVICE-ID are left out when nil.  They are appended with
\"?\", or \"&\" when URI already has a query, before any fragment."
  (let ((params (delq nil (list (and action
                                     (concat "action=" (url-hexify-string action)))
                                (and device-id
                                     (concat "device_id="
                                             (url-hexify-string device-id)))))))
    (if (null params)
        uri
      (let* ((hash (string-search "#" uri))
             (base (if hash (substring uri 0 hash) uri))
             (fragment (if hash (substring uri hash) "")))
        (concat base (if (string-search "?" base) "&" "?")
                (string-join params "&")
                fragment)))))

;;;; Account page

(defun neoment-auth-oauth-session-p ()
  "Return non-nil when the current session logged in with OAuth."
  (and neoment--client
       (equal (plist-get (neoment-client-refresh neoment--client) :kind) "oauth")))

(defun neoment-auth-account-page-url (info candidates &optional device-id)
  "Return the account page URL of INFO for the first supported action.
INFO is as given by `neoment-auth-get-account-management'.
CANDIDATES is a list of (ACTION . WITH-DEVICE-ID); the first ACTION of
CANDIDATES that the :actions of INFO lists is added, with DEVICE-ID
when WITH-DEVICE-ID is non-nil.  When none is listed the bare :uri is
returned."
  (let ((uri (plist-get info :uri))
        (candidate (seq-find (lambda (c) (member (car c) (plist-get info :actions)))
                             candidates)))
    (if candidate
        (neoment-auth-account-management-url
         uri (car candidate) (and (cdr candidate) device-id))
      uri)))

(defun neoment-auth-browse-account-page (url what &optional hint)
  "Open URL in the browser and tell the user to WHAT there.
WHAT is a phrase such as \"log out the session\".  Once the browser
opened, \"<What> on the page that opened\" is shown, followed by HINT
when non-nil.  Over SSH, or when the browser cannot be opened, the URL
is shown instead."
  (if (neoment-auth-remote-session-p)
      (neoment-notify--message
       (format "Open this URL in your browser to %s:\n%s" what url))
    (condition-case err
        (progn (browse-url url)
               (neoment-notify--message
                (format "%s on the page that opened%s"
                        (concat (upcase (substring what 0 1)) (substring what 1))
                        (or hint ""))))
      (error
       (neoment-notify--message
        (format "Could not open the browser (%s). Open this URL to %s:\n%s"
                (error-message-string err) what url)
        'warn)))))

(cl-defun neoment-auth-open-account-page (candidates device-id what
                                                     &key no-page hint)
  "Open the account management page of the current session's server.
CANDIDATES and DEVICE-ID are passed to `neoment-auth-account-page-url',
WHAT and HINT to `neoment-auth-browse-account-page'.  NO-PAGE is the
message shown when the server names no account page; it defaults to
\"The server did not say where to manage your account\".  Nothing is
done when the client changed before the server answered."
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
           (neoment-notify--error
            (or no-page "The server did not say where to manage your account")))
          (t
           (neoment-auth-browse-account-page
            (neoment-auth-account-page-url info candidates device-id)
            what hint))))))))

(defun neoment-auth-get-login-flows (homeserver callback)
  "Find the login methods HOMESERVER offers.
CALLBACK is called with (:ok METHODS) or (:error MESSAGE) and the OAuth
metadata.  Both requests run in parallel."
  (let (flows-result metadata metadata-done)
    (cl-labels
        ((finish ()
           (when (and flows-result metadata-done)
             (let ((available nil) (advertised nil) (token nil))
               (dolist (flow (neoment-json-get (plist-get flows-result :ok) 'flows))
                 (let ((type (alist-get 'type flow)))
                   (when (stringp type)
                     (push type advertised)
                     (pcase type
                       ("m.login.token" (setq token t))
                       ("m.login.password" (push 'password available))
                       ("m.login.sso" (push 'sso available))))))
               (unless token (setq available (delq 'sso available)))
               (when metadata (push 'oauth_device available))
               (let ((methods (seq-filter (lambda (m) (memq m available))
                                          neoment-auth-method-order)))
                 (funcall
                  callback
                  (cond
                   (methods (list :ok methods))
                   ((plist-get flows-result :error)
                    (list :error
                          (format "Could not fetch login methods from %s: %s"
                                  homeserver
                                  (neoment-http-error-message
                                   (plist-get flows-result :error)))))
                   (t (list :error
                            (concat "No supported login method. The server offers: "
                                    (string-join (nreverse advertised) ", ")))))
                  metadata))))))
      (neoment-http-request
       :url (concat homeserver "/_matrix/client/v3/login")
       :connect-timeout 5 :timeout 10
       :callback (lambda (result) (setq flows-result result) (finish)))
      (neoment-auth-get-oauth-metadata
       homeserver
       (lambda (result) (setq metadata result metadata-done t) (finish))))))

;;;; Login requests

(defun neoment-auth-set-tokens (client access-token refresh-token expires-in-ms)
  "Store ACCESS-TOKEN, REFRESH-TOKEN and the expiry in CLIENT.
EXPIRES-IN-MS is the token lifetime in milliseconds, or nil."
  (setf (neoment-client-access-token client) access-token
        (neoment-client-refresh-token client)
        (and (stringp refresh-token) refresh-token)
        (neoment-client-expires-at client)
        (and (numberp expires-in-ms)
             (+ (truncate (float-time)) (floor expires-in-ms 1000)))))

(defun neoment-auth-set-device-id (client device-id)
  "Store the DEVICE-ID the server gave to CLIENT, unless it gave none."
  (when (and (stringp device-id) (not (string-empty-p device-id)))
    (setf (neoment-client-device-id client) device-id)))

(defun neoment-auth--login-request (body callback current-p)
  "POST BODY to the login endpoint and call CALLBACK with the result.
CURRENT-P returns nil when the login attempt was superseded."
  (let ((client neoment--client))
    (neoment-http-request
     :method 'post
     :url (concat (neoment-client-homeserver client) "/_matrix/client/v3/login")
     :json (append body `((device_id . ,(neoment-client-device-id client))
                          (initial_device_display_name . "Neoment (Emacs)")))
     :callback
     (lambda (result)
       (if (or (not (eq client neoment--client)) (not (funcall current-p)))
           (funcall callback
                    (list :error
                          (list :error "The login was superseded by another login attempt")))
         (let ((data (plist-get result :ok)))
           (when (plist-member result :ok)
             (neoment-auth-set-tokens client (alist-get 'access_token data)
                                      (alist-get 'refresh_token data)
                                      (alist-get 'expires_in_ms data))
             (setf (neoment-client-user-id client) (alist-get 'user_id data))
             (neoment-auth-set-device-id client (alist-get 'device_id data))
             (let ((hs (neoment-auth--homeserver-from-well-known
                        (alist-get 'well_known data))))
               (when hs (setf (neoment-client-homeserver client) hs))))
           (funcall callback result)))))))

(defun neoment-auth-login-password (user password callback current-p)
  "Log in as USER with PASSWORD and call CALLBACK with the result.
CURRENT-P returns nil when the login attempt was superseded."
  (neoment-auth--login-request
   `((type . "m.login.password")
     (identifier . ((type . "m.id.user") (user . ,user)))
     (password . ,password)
     (refresh_token . t))
   callback current-p))

(defun neoment-auth-login-token (token callback current-p)
  "Log in with the SSO login TOKEN and call CALLBACK with the result.
CURRENT-P returns nil when the login attempt was superseded."
  (neoment-auth--login-request
   `((type . "m.login.token") (token . ,token))
   callback current-p))

;;;; Login result

(defun neoment-auth-handle-login-result (result)
  "Finish a login with RESULT, (:ok ...) or (:error ERR)."
  (if (plist-get result :error)
      (neoment-notify--error
       (concat "Error logging in: "
               (neoment-http-error-message (plist-get result :error))))
    (neoment-notify--message
     (format "Login successful as %s" (neoment-user-id)))
    (neoment-storage-save-session)
    (neoment-sync-start)
    (neoment-rooms-open)))

(defun neoment-auth-result-handler (ctx)
  "Return a login result handler for the attempt CTX."
  (let ((generation (plist-get ctx :generation)))
    (lambda (result)
      (when (neoment-auth--current-p generation)
        (neoment-auth-handle-login-result result)))))

(defun neoment-auth-current-function (ctx)
  "Return a function telling whether the attempt CTX is still current."
  (let ((generation (plist-get ctx :generation)))
    (lambda () (neoment-auth--current-p generation))))

;;;; Password login

(defun neoment-auth--reuse-device-id (user)
  "Ask for the device id of the saved session when it belongs to USER.
A saved session is still there when it was too old to be restored.  It
may exist on the server, and then its encryption keys stay in use.
Another account gets an id of its own.  Nothing changes when USER is
nil, so not known yet."
  (let* ((saved (neoment-storage-read-session))
         (id (alist-get 'device_id saved))
         (client neoment--client)
         (user-id (alist-get 'user_id saved)))
    (when (and user (stringp id) (stringp user-id))
      (cond
       ((and (equal (alist-get 'homeserver saved) (neoment-client-homeserver client))
             (or (equal user user-id)
                 (string-prefix-p (concat "@" user ":") user-id)))
        (neoment-auth-set-device-id client id))
       ((equal id (neoment-client-device-id client))
        (setf (neoment-client-device-id client) (neoment-client-new-device-id)))))))

(defun neoment-auth--password-login (ctx)
  "Run the password login for the attempt CTX."
  (let ((user (or (plist-get ctx :user-id)
                  (string-trim (read-string "Username: ")))))
    (if (string-empty-p user)
        (neoment-notify--message "Login cancelled")
      (neoment-auth--reuse-device-id user)
      (let ((password (read-passwd "Password: ")))
        (if (string-empty-p password)
            (neoment-notify--message "Login cancelled")
          (neoment-auth-login-password user password
                                       (neoment-auth-result-handler ctx)
                                       (neoment-auth-current-function ctx)))))))

(defun neoment-auth--run-method (method ctx)
  "Run the login METHOD for the attempt CTX."
  (neoment-auth--reuse-device-id (plist-get ctx :user-id))
  (pcase method
    ('password (neoment-auth--password-login ctx))
    ('sso (neoment-sso-login ctx))
    ('oauth_device (neoment-oauth-device-login ctx))))

(defun neoment-auth--choose-method (methods ctx)
  "Pick one of METHODS and run it for the attempt CTX."
  (let ((forced neoment-login-method))
    (cond
     (forced
      (if (memq forced methods)
          (neoment-auth--run-method forced ctx)
        (neoment-notify--error
         (format "Login method '%s' is not offered by the server. It offers: %s"
                 forced (mapconcat #'symbol-name methods ", ")))))
     ((memq 'oauth_device methods)
      (neoment-auth--run-method 'oauth_device ctx))
     ((= (length methods) 1)
      (neoment-auth--run-method (car methods) ctx))
     (t
      (let* ((labels (mapcar (lambda (m)
                               (cons (alist-get m neoment-auth-method-labels) m))
                             methods))
             (choice (condition-case nil
                         (completing-read "Login method: " labels nil t)
                       (quit nil)))
             (method (cdr (assoc choice labels))))
        (when (neoment-auth--current-p (plist-get ctx :generation))
          (if method
              (neoment-auth--run-method method ctx)
            (neoment-notify--message "Login cancelled"))))))))

;;;; Entry point

(defun neoment-auth--fetch-ignored-users ()
  "Fetch `m.ignored_user_list' once for a cache that had no ignored list.
Only when the restored session has a sync token and the ignored list is
still unknown: an incremental sync does not resend an unchanged list.
The answer applies only while the list is still unknown, so a list that
sync delivered first wins.  A failure leaves the list unknown."
  (when (and (neoment-client-sync-token neoment--client)
             (not (neoment-ignored-users-known-p)))
    (let ((client neoment--client))
      (neoment-api-get-account-data
       "m.ignored_user_list"
       (lambda (result)
         (when (and (eq client neoment--client)
                    (not (plist-get result :error))
                    (not (neoment-ignored-users-known-p)))
           (neoment-client-set-ignored-users
            (neoment-ignored-users-from-content (plist-get result :ok)))))))))

(defun neoment-auth--fetch-image-packs ()
  "Fetch the image pack account data once for a cache that lacked it.
Only when the restored session has a sync token: an incremental sync
does not resend unchanged account data.  Each of `im.ponies.user_emotes'
and `im.ponies.emote_rooms' still unknown is fetched, and its answer
applies only while that type is still unknown, so data that sync
delivered first wins.  A failure leaves the type unknown, silently."
  (when (neoment-client-sync-token neoment--client)
    (let ((client neoment--client))
      (dolist (entry neoment-client-image-pack-data-types)
        (let ((type (car entry)))
          (unless (neoment-client-image-pack-data-known-p type)
            (neoment-api-get-account-data
             type
             (lambda (result)
               (when (and (eq client neoment--client)
                          (not (plist-get result :error))
                          (not (neoment-client-image-pack-data-known-p type)))
                 (neoment-client-set-image-pack-data
                  type (plist-get result :ok)))))))))))

(defun neoment-login ()
  "Log in to a Matrix homeserver.
A saved session is restored when possible."
  (neoment-auth-cancel-pending)
  (cl-incf neoment--login-generation)
  (let ((generation neoment--login-generation))
    (if (neoment-storage-restore-session)
        (progn (neoment-auth--fetch-ignored-users)
               (neoment-auth--fetch-image-packs)
               (neoment-sync-start)
               (neoment-rooms-open))
      (let* ((input (read-string "Matrix ID or server: "))
             (parsed (neoment-auth-parse-server-name input)))
        (cond
         ((and (null parsed) (string-empty-p (string-trim input)))
          (neoment-notify--message "Login cancelled"))
         ((null parsed)
          (neoment-notify--error (concat "Invalid Matrix ID or server: " input)))
         (t
          (let ((server (car parsed)))
            (neoment-notify--message
             (format "Looking up the homeserver for %s..." server))
            (neoment-auth-discover
             server
             (lambda (homeserver)
               (when (neoment-auth--current-p generation)
                 (neoment-client-reset homeserver)
                 (neoment-auth-get-login-flows
                  homeserver
                  (lambda (result metadata)
                    (when (neoment-auth--current-p generation)
                      (if (plist-get result :error)
                          (neoment-notify--error (plist-get result :error))
                        (neoment--defer
                         (lambda ()
                           (when (neoment-auth--current-p generation)
                             (neoment-auth--choose-method
                              (plist-get result :ok)
                              (list :homeserver homeserver
                                    :user-id (cdr parsed)
                                    :generation generation
                                    :oauth-metadata metadata)))))))))))))))))))

;;;; Session expiry and logout

(defun neoment-auth-end-local-session (&optional client may-exist keep-keys)
  "End the session of CLIENT on this machine, without asking the server.
Sync stops, the saved session, cache and UI state are deleted, and a
new client is started for the homeserver of CLIENT, which defaults to
the current client.  With MAY-EXIST, the session may still exist on the
server: the encryption keys and the device id are kept, so the next
login goes on with them.  With KEEP-KEYS only the keys are kept.
Otherwise the keys are deleted too.  Nothing happens when CLIENT is not
the current client, since its session already ended."
  (when (or (null client) (eq client neoment--client))
    (let ((client neoment--client))
      (neoment-sync-stop t)
      ;; The files are deleted after the reset, when nothing can save
      ;; this session again.
      (unwind-protect
          (neoment-client-reset (neoment-client-homeserver client))
        (unless may-exist
          (setf (neoment-client-device-id neoment--client)
                (neoment-client-new-device-id)))
        (neoment-storage-clear-session)
        (neoment-crypto-stop)
        (when (and (not may-exist) (not keep-keys) (neoment-client-user-id client))
          (neoment-crypto-delete-store (neoment-client-user-id client)
                                       (neoment-client-device-id client)))))))

(defun neoment-auth-session-expired (&optional may-exist)
  "End the session after the server rejected it, once.
MAY-EXIST is as in `neoment-auth-end-local-session'.  The encryption
keys are also kept when another Emacs uses them, which then deletes them
itself."
  (when (neoment-logged-in-p)
    (neoment-auth-end-local-session
     nil may-exist
     (neoment-crypto-store-locked-p
      (neoment-user-id) (neoment-client-device-id neoment--client)))
    (neoment-notify--error "Session expired, please log in again")))

(defun neoment-auth--logout-request (callback)
  "Invalidate the session on the server and call CALLBACK with the result."
  (let* ((client neoment--client)
         (refresh (neoment-client-refresh client)))
    (if (and (equal (plist-get refresh :kind) "oauth")
             (plist-get refresh :revocation-endpoint)
             (neoment-client-refresh-token client))
        (neoment-oauth-revoke (plist-get refresh :revocation-endpoint)
                              (plist-get refresh :client-id)
                              (neoment-client-refresh-token client)
                              callback)
      (neoment-api-request 'post "/_matrix/client/v3/logout"
                           :json nil :callback callback))))

(defconst neoment-auth--logout-prompt
  (concat "Are you sure you want to log out?\n"
          "All saved data will be lost. ")
  "Prompt of `neoment-logout'.")

;;;###autoload
(defun neoment-logout ()
  "Log out and delete the saved session data."
  (interactive)
  (cond
   ((not (neoment-logged-in-p))
    (neoment-notify--error "Not logged in"))
   ((not (y-or-n-p neoment-auth--logout-prompt))
    (neoment-notify--message "Operation canceled"))
   (t
    (let ((client neoment--client))
      (neoment-auth--logout-request
       (lambda (result)
         (when (eq client neoment--client)
           (if (plist-get result :error)
               (neoment-notify--error
                (concat "Logout failed: "
                        (neoment-http-error-message (plist-get result :error))))
             (neoment-auth-end-local-session client)
             (neoment-notify--message "Logout successful")))))))))

(provide 'neoment-auth)
;;; neoment-auth.el ends here
