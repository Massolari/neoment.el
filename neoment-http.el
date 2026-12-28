;;; neoment-http.el --- HTTP layer for Neoment  -*- lexical-binding: t; -*-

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

;; `neoment-http-request' is the only function that touches the
;; network.  It calls back with (:ok DATA) or (:error ERR), where ERR is
;; a plist (:status :errcode :error :soft-logout).
;;
;; `neoment-api-request' sends authenticated requests to the
;; homeserver: it refreshes the token first when needed, adds the
;; `Authorization' header only for homeserver URLs, handles
;; M_UNKNOWN_TOKEN and drops responses that belong to a replaced client.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'seq)
(require 'url-util)
(require 'url-parse)
(require 'url)
(require 'url-http)
(require 'plz nil t)
(require 'neoment-config)
(require 'neoment-client)

(declare-function plz "plz")
(declare-function plz-error-response "plz")
(declare-function plz-error-curl-error "plz")
(declare-function plz-error-message "plz")
(declare-function plz-response-status "plz")
(declare-function plz-response-body "plz")

(defvar url-http-end-of-headers)
(defvar url-http-response-status)

;;;; JSON

(defun neoment-json-decode (string)
  "Parse the JSON STRING.
Objects become alists with symbol keys, arrays become lists, null
becomes nil and false becomes `:false'.  An empty STRING gives nil."
  (if (or (null string) (string-empty-p (string-trim string)))
      nil
    (json-parse-string string :object-type 'alist :array-type 'list
                       :null-object nil :false-object :false)))

(defun neoment-json--alist-p (object)
  "Return non-nil when OBJECT is a non-empty proper list of conses.
Each element's car must be a string or a symbol (nil included, since
`neoment-json-decode' turns the key \"nil\" into the symbol nil)."
  (and (consp object)
       (proper-list-p object)
       (seq-every-p (lambda (element)
                      (and (consp element)
                           (or (stringp (car element))
                               (symbolp (car element)))))
                    object)))

(defun neoment-json--normalize (object)
  "Return OBJECT ready for `json-serialize'.
A non-empty list is an object when `neoment-json--alist-p' accepts it:
string keys are turned into symbols.  Any other non-empty proper list
is an array and becomes a vector.  Values and array elements are
normalized recursively; nil stays the empty object.  An improper list
that is not an alist signals an error."
  (cond
   ((vectorp object) (vconcat (mapcar #'neoment-json--normalize object)))
   ((neoment-json--alist-p object)
    (mapcar (lambda (pair)
              (cons (if (stringp (car pair)) (intern (car pair)) (car pair))
                    (neoment-json--normalize (cdr pair))))
            object))
   ((consp object)
    (unless (proper-list-p object)
      (error "Cannot encode %S as JSON" object))
    (vconcat (mapcar #'neoment-json--normalize object)))
   (t object)))

(defun neoment-json-encode (object)
  "Serialize OBJECT to a JSON string.
Objects are alists (symbol or string keys; nil is the empty object),
arrays are vectors or lists that are not alists (so the output of
`neoment-json-decode' can be encoded again), `:false' is false, `:null'
is null and t is true.  Plists are not accepted: a list such as
\(:a 1 :b 2) is not an alist, so it is treated as an array and
`json-serialize' rejects its keyword elements.  Convert plists with
`neoment-storage--plist-to-alist' first.  An improper list that is not
an alist signals an error."
  (json-serialize (neoment-json--normalize object)
                  :null-object :null :false-object :false))

(defun neoment-json-get (object &rest keys)
  "Follow KEYS (symbols) into the parsed JSON OBJECT."
  (let ((value object))
    (while (and keys value)
      (setq value (and (listp value) (alist-get (pop keys) value))))
    (if keys nil value)))

(defun neoment-json-true-p (value)
  "Return non-nil when VALUE is a parsed JSON true."
  (eq value t))

;;;; Errors

(defun neoment-http-transient-p (err)
  "Return non-nil when ERR is a transient failure.
That is a failure without status (network), or a 408, 429 or 5xx."
  (let ((status (plist-get err :status)))
    (or (null status) (memq status '(408 429)) (>= status 500))))

(defun neoment-http-error-message (err)
  "Return a readable message for ERR."
  (cond
   ((stringp err) err)
   ((plist-get err :error))
   ((plist-get err :errcode))
   ((plist-get err :status) (format "HTTP %d" (plist-get err :status)))
   (t "Unknown error")))

(defun neoment-http--response-error (status body)
  "Return the error plist of an HTTP STATUS response with BODY."
  (let* ((data (and (stringp body)
                    (ignore-errors (neoment-json-decode body))))
         (data (and (consp data) (consp (car data)) data)))
    (list :status status
          :errcode (alist-get 'errcode data)
          :error (or (alist-get 'error data)
                     (alist-get 'error_description data))
          :soft-logout (eq (alist-get 'soft_logout data) t)
          :data data)))

(defun neoment-http--parse-error (plz-err)
  "Convert the `plz-error' PLZ-ERR into an error plist."
  (let ((response (plz-error-response plz-err))
        (curl (plz-error-curl-error plz-err)))
    (cond
     (response
      (neoment-http--response-error (plz-response-status response)
                                    (plz-response-body response)))
     (curl
      (list :status nil :curl-code (car curl)
            :error (or (cdr curl) "Network error")))
     (t (list :status nil :error (or (plz-error-message plz-err)
                                     "Network error"))))))

;;;; Requests

(defun neoment-http-query-string (query)
  "Build a query string from the alist QUERY.
A value that is a list adds the key once per element."
  (mapconcat
   (lambda (pair)
     (let ((key (url-hexify-string (format "%s" (car pair))))
           (value (cdr pair)))
       (mapconcat (lambda (v)
                    (concat key "=" (url-hexify-string (format "%s" v))))
                  (if (listp value) value (list value))
                  "&")))
   (seq-filter #'cdr query)
   "&"))

(defun neoment-http-url (url query)
  "Return URL with the alist QUERY appended."
  (let ((qs (and query (neoment-http-query-string query))))
    (if (and qs (not (string-empty-p qs)))
        (concat url (if (string-search "?" url) "&" "?") qs)
      url)))

;;;;; Process registry

(defvar neoment-http--processes (make-hash-table :test 'eq)
  "Processes used by Neoment's requests, as a set.
A `url.el' connection stays here after the request is done, while
`url.el' keeps it open for reuse, so `neoment-http-shutdown' can close
it too.")

(defvar neoment-http--generation 0
  "Counter increased by `neoment-http-shutdown'.
Requests sent before a shutdown drop their callback.")

(defvar neoment-http-shutdown-hook nil
  "Hook run by `neoment-http-shutdown' after the requests are ended.
The callbacks of the ended requests never run, so a module that keeps
state until a callback clears it (a request marked as in flight, for
example) clears that state here.")

(defvar-local neoment-http--owned nil
  "Non-nil in the buffer of a request sent by Neoment.
The value is a function that ends the request, and does nothing once
the request is done.  The buffers of a redirected request share it.
`neoment-http-shutdown' kills only these buffers, and deletes a
registered connection only while it is idle or serving one of them.")

(defun neoment-http--register (process)
  "Add PROCESS to `neoment-http--processes' when it is live.
Dead entries are removed first.  Return PROCESS."
  (when (and (processp process) (process-live-p process))
    (let (dead)
      (maphash (lambda (p _) (unless (process-live-p p) (push p dead)))
               neoment-http--processes)
      (dolist (p dead) (remhash p neoment-http--processes)))
    (puthash process t neoment-http--processes))
  process)

(defun neoment-http--own (buffer abort)
  "Mark BUFFER as the buffer of a Neoment request and register its process.
ABORT is the value of `neoment-http--owned' there.
A `url.el' buffer also hands the mark to the buffer it is redirected
to when it is killed, since `url.el' may kill it before the redirected
request ends.  Return BUFFER."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (setq neoment-http--owned abort)
      (add-hook 'kill-buffer-hook #'neoment-http--own-redirect nil t))
    (neoment-http--register (get-buffer-process buffer)))
  buffer)

(defun neoment-http--redirect-buffer (buffer)
  "Return the live buffer `url.el' redirected BUFFER to, or nil."
  (let ((redirect (buffer-local-value 'url-redirect-buffer buffer)))
    (and (buffer-live-p redirect) (not (eq redirect buffer)) redirect)))

(defun neoment-http--own-redirect ()
  "Mark the buffer the current buffer was redirected to as owned."
  (let ((redirect (neoment-http--redirect-buffer (current-buffer))))
    (when (and redirect (not (buffer-local-value 'neoment-http--owned redirect)))
      (neoment-http--own redirect neoment-http--owned))))

(defun neoment-http--owned-buffers ()
  "Return the live buffers of Neoment requests.
The buffers they were redirected to are marked as owned and included."
  (let ((pending (seq-filter (lambda (b) (buffer-local-value 'neoment-http--owned b))
                             (buffer-list)))
        (owned nil))
    (while pending
      (let ((buffer (pop pending)))
        (when (and (buffer-live-p buffer) (not (memq buffer owned)))
          (push buffer owned)
          (let ((redirect (neoment-http--redirect-buffer buffer)))
            (when redirect
              (neoment-http--own redirect
                                 (buffer-local-value 'neoment-http--owned buffer))
              (push redirect pending))))))
    owned))

;; `delete-process' waits for the name lookup of a `:nowait' connection,
;; and on GNU/Linux it never returns when the lookup ends at that very
;; moment (it loops while `gai_suspend' is non-zero, which is always the
;; case for a finished lookup).  `kill-buffer' deletes the processes of
;; the buffer in the same way.
(defun neoment-http--delete-process (process)
  "Delete PROCESS without waiting for a name lookup.
A network connection in use is detached from `url.el' first: otherwise,
when it was reused, `url.el' sends its request again on a new
connection.  An idle one has no buffer and keeps its sentinel, which
removes it from the connections `url.el' reuses.  While its name lookup
is pending, a connection is deleted only when its attempt ends."
  (when (and (eq (process-type process) 'network) (process-buffer process))
    (set-process-buffer process nil)
    (set-process-filter process #'ignore)
    (set-process-sentinel process #'ignore)
    (set-process-query-on-exit-flag process nil))
  (if (not (and (eq (process-status process) 'connect)
                (null (process-contact process t t))))
      (delete-process process)
    ;; Without TLS parameters Emacs skips the handshake, which could ask
    ;; about a certificate, and runs the sentinel once connected.
    (when (fboundp 'gnutls-asynchronous-parameters)
      (gnutls-asynchronous-parameters process nil))
    (set-process-sentinel process
                          (lambda (process _event)
                            (set-process-sentinel process #'ignore)
                            (delete-process process)))))

(defun neoment-http-shutdown ()
  "End every request Neoment has in flight and close its connections.
Callbacks of the requests sent before this call are dropped, and
`neoment-http-shutdown-hook' runs.  A pooled connection that another
package is using at this moment is left alone, together with its
buffer.  Requests sent afterwards behave normally."
  (setq neoment-http--generation (1+ neoment-http--generation))
  (let ((buffers (neoment-http--owned-buffers))
        processes)
    (dolist (buffer buffers)
      (when (buffer-live-p buffer)
        (funcall (buffer-local-value 'neoment-http--owned buffer)))
      ;; A request whose callback is running is done, but has a buffer.
      (neoment-http--kill-buffer buffer))
    (maphash (lambda (p _) (push p processes)) neoment-http--processes)
    (clrhash neoment-http--processes)
    (dolist (process processes)
      (when (process-live-p process)
        (if (buffer-live-p (process-buffer process))
            ;; A pooled connection serving another package's request:
            ;; keep it, so a later shutdown closes it once it is idle.
            (neoment-http--register process)
          (neoment-http--delete-process process)))))
  (run-hooks 'neoment-http-shutdown-hook))

(defun neoment-http--safe-call (callback result)
  "Call CALLBACK with RESULT, reporting errors instead of signalling."
  (when callback
    (condition-case err
        (funcall callback result)
      (error
       (message "[Neoment] Error in request callback: %s"
                (error-message-string err))))))

(cl-defun neoment-http-request (&key (method 'get) url query headers json body form
                                     body-file content-type (as 'json)
                                     output-file connect-timeout timeout
                                     callback)
  "Send an HTTP request and call CALLBACK with the result.
METHOD is a symbol (`get', `post', `put', `delete').  URL is the
full URL and QUERY an alist of query parameters.  HEADERS is an alist
of extra headers.  The body is JSON (an object for
`neoment-json-encode'), BODY (a string that already holds JSON, sent
unchanged), FORM (an alist sent form-encoded) or
BODY-FILE (a file sent as binary with CONTENT-TYPE).  AS is `json'
\(parse the response), `string' or `file' (save it in OUTPUT-FILE).
CONNECT-TIMEOUT and TIMEOUT are in seconds.

CALLBACK receives (:ok DATA) or (:error ERR), unless
`neoment-http-shutdown' runs first.  The request is sent with the
backend chosen by `neoment-http-backend'.  Return the process, when
there is one; it is registered for `neoment-http-shutdown'."
  (let* ((full-url (neoment-http-url url query))
         (headers (copy-sequence headers))
         (generation neoment-http--generation)
         (callback (and callback
                        (lambda (result)
                          (when (= generation neoment-http--generation)
                            (funcall callback result))))))
    (cond
     ((or json body)
      (setq body (neoment-http--unibyte (or body (neoment-json-encode json))))
      (push '("Content-Type" . "application/json") headers))
     (form
      (setq body (neoment-http-query-string form))
      (push '("Content-Type" . "application/x-www-form-urlencoded") headers))
     (body-file
      (push (cons "Content-Type" (or content-type "application/octet-stream"))
            headers)))
    (when (and (memq method '(post put)) (null body) (null body-file))
      (setq body "{}")
      (push '("Content-Type" . "application/json") headers))
    (neoment-http--register
     (if (eq (neoment-http-backend) 'plz)
         (if (fboundp 'plz)
             (neoment-http--plz method full-url headers body body-file as output-file
                                connect-timeout timeout callback)
           (neoment-http--safe-call
            callback (list :error (list :status nil
                                        :error "The plz package is not installed"))))
       (neoment-http--url method full-url headers body body-file as output-file
                          (and (or connect-timeout timeout)
                               (max (or connect-timeout 0) (or timeout 0)))
                          callback)))))

(defun neoment-http-backend ()
  "Return the backend to use for requests: `plz' or `url'."
  (pcase neoment-http-backend
    ('plz 'plz)
    ('url 'url)
    (_ (if (or (featurep 'plz) (require 'plz nil t)) 'plz 'url))))

(defun neoment-http--success (as data)
  "Return the result of a successful response DATA read AS."
  (if (eq as 'json)
      (condition-case nil
          (list :ok (neoment-json-decode data))
        ;; The parser's error can quote the response, which may hold keys.
        (error (list :error (list :status nil :error "Invalid JSON"))))
    (list :ok data)))

;;;;; plz backend

(defun neoment-http--plz (method url headers body body-file as output-file
                                 connect-timeout timeout callback)
  "Send the request with `plz'.
METHOD, URL, HEADERS, BODY, BODY-FILE, AS, OUTPUT-FILE,
CONNECT-TIMEOUT, TIMEOUT and CALLBACK are as in `neoment-http-request'.
Return the curl process, whose buffer is marked as owned."
  (let ((process
         (apply #'plz method url
                :headers headers
                :as (pcase as
                      ('file `(file ,output-file))
                      (_ 'string))
                :then (lambda (data)
                        (neoment-http--safe-call callback (neoment-http--success as data)))
                :else (lambda (plz-err)
                        (neoment-http--safe-call
                         callback (list :error (neoment-http--parse-error plz-err))))
                :noquery t
                (append (cond (body-file (list :body `(file ,body-file) :body-type 'binary))
                              (body (list :body body)))
                        (and connect-timeout (list :connect-timeout connect-timeout))
                        (and timeout (list :timeout timeout))))))
    (when (processp process)
      ;; plz reports the error and kills the buffer by itself.
      (neoment-http--own (process-buffer process)
                         (lambda () (delete-process process))))
    process))

;;;;; url.el backend

(defun neoment-http--file-bytes (file)
  "Return the contents of FILE as a unibyte string."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert-file-contents-literally file)
    (buffer-string)))

(defun neoment-http--unibyte (string)
  "Return STRING encoded as UTF-8 bytes in a unibyte string."
  (if (multibyte-string-p string)
      (encode-coding-string string 'utf-8)
    string))

(defun neoment-http--url-error-text (error-info)
  "Return a readable text for the `url.el' ERROR-INFO."
  (cond
   ((null error-info) "Network error")
   ((consp error-info)
    (mapconcat (lambda (x) (format "%s" x)) (cdr error-info) " "))
   (t (format "%s" error-info))))

(defun neoment-http--url-result (status as output-file)
  "Return the result of the `url.el' response in the current buffer.
STATUS is the status plist `url-retrieve' passed to its callback.  AS
and OUTPUT-FILE are as in `neoment-http-request'."
  (let* ((code (and (boundp 'url-http-response-status) url-http-response-status))
         (start (if (and (boundp 'url-http-end-of-headers)
                         (markerp url-http-end-of-headers))
                    (min (point-max) (1+ url-http-end-of-headers))
                  (point-min)))
         (raw (buffer-substring-no-properties start (point-max))))
    (cond
     ((and (numberp code) (>= code 200) (< code 300))
      (if (eq as 'file)
          (let ((coding-system-for-write 'binary))
            (write-region raw nil output-file nil 'silent)
            (list :ok output-file))
        (neoment-http--success as (decode-coding-string raw 'utf-8))))
     ((numberp code)
      (list :error (neoment-http--response-error code (decode-coding-string raw 'utf-8))))
     (t
      (list :error (list :status nil
                         :error (neoment-http--url-error-text
                                 (plist-get status :error))))))))

(defun neoment-http--kill-buffer (buffer)
  "Kill BUFFER and its process without asking."
  (when (buffer-live-p buffer)
    (let ((process (get-buffer-process buffer)))
      (when process (neoment-http--delete-process process)))
    (let ((kill-buffer-query-functions nil))
      (kill-buffer buffer))))

(defun neoment-http--url (method url headers body body-file as output-file timeout callback)
  "Send the request with the built-in `url.el'.
METHOD, URL, HEADERS, BODY, BODY-FILE, AS, OUTPUT-FILE and CALLBACK are
as in `neoment-http-request'.  TIMEOUT is the total timeout in seconds:
when it passes, the request fails without a status."
  ;; `url-http' refuses a request whose text is multibyte, which happens
  ;; as soon as one header is multibyte and the body has non-ASCII
  ;; bytes, so every part is made unibyte.
  (let* ((url (neoment-http--unibyte url))
         (url-request-method (neoment-http--unibyte (upcase (symbol-name method))))
         (url-request-extra-headers
          (mapcar (lambda (h) (cons (neoment-http--unibyte (car h))
                                    (neoment-http--unibyte (cdr h))))
                  headers))
         (url-request-data (cond (body-file (neoment-http--file-bytes body-file))
                                 ((and body (multibyte-string-p body))
                                  (encode-coding-string body 'utf-8))
                                 (t body)))
         (generation neoment-http--generation)
         (done nil)
         (timer nil)
         (buffer nil))
    (cl-labels ((finish (result)
                  (unless done
                    (setq done t)
                    (when (timerp timer) (cancel-timer timer))
                    (neoment-http--safe-call callback result)))
                (abort (&optional (text "Request cancelled"))
                  (unless done
                    (finish (list :error (list :status nil :error text)))
                    (dolist (b (neoment-http--owned-buffers))
                      (when (eq (buffer-local-value 'neoment-http--owned b) #'abort)
                        (neoment-http--kill-buffer b))))))
      (condition-case err
          (setq buffer
                (url-retrieve
                 url
                 (lambda (status)
                   (let ((response (current-buffer)))
                     (unwind-protect
                         ;; After a timeout or `neoment-http-shutdown' the
                         ;; response is not read, so a download writes no file.
                         (if (and (not done) (= generation neoment-http--generation))
                             (finish (neoment-http--url-result status as output-file))
                           (setq done t)
                           (when (timerp timer) (cancel-timer timer)))
                       (neoment-http--kill-buffer response))))
                 nil t t))
        (error (finish (list :error (list :status nil
                                          :error (error-message-string err))))))
      (neoment-http--own buffer #'abort)
      (let ((process (and (buffer-live-p buffer) (get-buffer-process buffer))))
        (when process
          (set-process-query-on-exit-flag process nil))
        (when (and timeout (not done))
          (setq timer (run-at-time timeout nil #'abort "Operation timed out")))
        process))))

(defun neoment-http-cancel-function (process)
  "Return a function that ends the request just sent with PROCESS.
It does nothing once the request is done, even when PROCESS then serves
another request."
  (let ((buffer (and (processp process) (process-buffer process))))
    (or (and (buffer-live-p buffer)
             (buffer-local-value 'neoment-http--owned buffer))
        #'ignore)))

;;;; Authenticated requests

(defvar neoment-http-ensure-token-function nil
  "Function called before an authenticated request.
It is called with the client, a function to call with no argument
once the token is fresh, and a function to call with an error plist
when the request must fail instead.")

(defvar neoment-http-unknown-token-function nil
  "Function called when a request fails with M_UNKNOWN_TOKEN.
It is called with the client, the error, the access token the
request used, a function that resends the request and a function
that gives up with the error.")

(defun neoment-http-homeserver-url-p (url &optional client)
  "Return non-nil when URL belongs to the homeserver of CLIENT."
  (let ((hs (neoment-client-homeserver (or client neoment--client))))
    (and hs (string-prefix-p (concat hs "/") url))))

(defun neoment-api-url (path &optional client)
  "Return the URL of PATH on the homeserver of CLIENT.
PATH may already be a full URL."
  (if (string-match-p "\\`https?://" path)
      path
    (concat (neoment-client-homeserver (or client neoment--client)) path)))

(defun neoment-api-encode (string)
  "Percent-encode STRING for use as a single path segment."
  (url-hexify-string string))

(cl-defun neoment-api-request (method path &rest args
                                      &key callback (client neoment--client)
                                      retried (send-function #'funcall)
                                      &allow-other-keys)
  "Send an authenticated METHOD request to PATH on the homeserver.
ARGS are passed to `neoment-http-request' (except CLIENT, RETRIED and
SEND-FUNCTION).
CALLBACK is called with the result, unless CLIENT stopped being the
current client in the meantime.  RETRIED is non-nil for a resend.
SEND-FUNCTION is called each time the request is about to be sent: after
a token refresh, and again for a resend.  Its argument is a function
that sends the request and returns its process."
  (if (null client)
      (neoment-http--safe-call callback
                               (list :error (list :error "Not logged in")))
    (let ((http-args (cl-loop for (k v) on args by #'cddr
                              unless (memq k '(:callback :client :retried :send-function))
                              append (list k v)))
          (generation neoment-http--generation)
          (send nil))
      (setq
       send
       (lambda ()
         ;; A request waiting for a token refresh is dropped when
         ;; `neoment-http-shutdown' ran in the meantime.
         (when (and (eq client neoment--client)
                    (= generation neoment-http--generation))
           (let* ((url (neoment-api-url path client))
                  (token (neoment-client-access-token client))
                  (headers (append
                            (and token (neoment-http-homeserver-url-p url client)
                                 (list (cons "Authorization"
                                             (concat "Bearer " token))))
                            (plist-get http-args :headers))))
             (funcall
              send-function
              (lambda ()
                (apply
                 #'neoment-http-request
                 :method method :url url :headers headers
                 :callback
                 (lambda (result)
                   (when (eq client neoment--client)
                     (let ((err (plist-get result :error)))
                       (if (and err (not retried)
                                (equal (plist-get err :errcode) "M_UNKNOWN_TOKEN")
                                neoment-http-unknown-token-function)
                           (funcall neoment-http-unknown-token-function
                                    client err token
                                    (lambda ()
                                      (apply #'neoment-api-request method path
                                             :retried t args))
                                    (lambda ()
                                      (neoment-http--safe-call callback result)))
                         (neoment-http--safe-call callback result)))))
                 (cl-loop for (k v) on http-args by #'cddr
                          unless (eq k :headers) append (list k v)))))))))
      (if neoment-http-ensure-token-function
          (funcall neoment-http-ensure-token-function client send
                   (lambda (err)
                     (when (and (eq client neoment--client)
                                (= generation neoment-http--generation))
                       (neoment-http--safe-call callback (list :error err)))))
        (funcall send)))))

;;;; Matrix endpoints

(defun neoment-api-uuid ()
  "Return a random version 4 UUID string."
  (format "%04x%04x-%04x-4%03x-%x%03x-%04x%04x%04x"
          (random #x10000) (random #x10000) (random #x10000) (random #x1000)
          (+ 8 (random 4)) (random #x1000)
          (random #x10000) (random #x10000) (random #x10000)))

(defun neoment-api-txn-id ()
  "Return a new transaction id."
  (concat "neoment-el-" (neoment-api-uuid)))

(defun neoment-api-room-path (room-id &rest segments)
  "Return the client API path of ROOM-ID followed by SEGMENTS."
  (concat "/_matrix/client/v3/rooms/" (neoment-api-encode room-id)
          (mapconcat (lambda (s) (concat "/" (neoment-api-encode s))) segments "")))

;;;;; Encryption check

(defvar neoment-api--encryption-requests (make-hash-table :test 'equal)
  "Encryption fetches in flight: room id -> (nil . CALLBACKS).
An answer is used only while the entry it was sent for is still here.")

(defun neoment-api--forget-encryption-fetches ()
  "Forget the encryption fetches in flight.
Run on client reset and when Neoment quits: the events waiting for an
answer are then never sent."
  (clrhash neoment-api--encryption-requests))

(add-hook 'neoment-client-reset-hook #'neoment-api--forget-encryption-fetches)
(add-hook 'neoment-http-shutdown-hook #'neoment-api--forget-encryption-fetches)

(defun neoment-api--call-all (callbacks value)
  "Call each of CALLBACKS, oldest first, with VALUE.
An error in one callback is reported and does not stop the others."
  (dolist (callback (reverse callbacks))
    (with-demoted-errors "neoment: request callback failed: %S"
      (funcall callback value))))

(defun neoment-api-with-room-encryption (room callback)
  "Call CALLBACK with the encryption of ROOM, fetching it when unknown.
CALLBACK gets `encrypted', `unencrypted' or nil (still unknown, after a
failed fetch).  The `m.room.encryption' state is fetched once for
concurrent callers: found means encrypted, `404 M_NOT_FOUND' means
unencrypted, unless the room became encrypted in the meantime.  A
change marks ROOM as changed, so its buffers are rendered again."
  (if (neoment-room-encryption room)
      (funcall callback (neoment-room-encryption room))
    (let* ((id (neoment-room-id room))
           (entry (gethash id neoment-api--encryption-requests)))
      (if entry
          (push callback (cdr entry))
        (setq entry (list nil callback))
        (puthash id entry neoment-api--encryption-requests)
        (let ((answer
               (lambda (result)
                 (when (eq entry (gethash id neoment-api--encryption-requests))
                   (remhash id neoment-api--encryption-requests)
                   (let ((err (plist-get result :error))
                         ;; Another struct when the room was left and
                         ;; joined again meanwhile.
                         (room (or (neoment-has-room id) room)))
                     (when (cond
                            ((not err) (neoment-room-set-encryption room 'encrypted))
                            ((and (eql (plist-get err :status) 404)
                                  (equal (plist-get err :errcode) "M_NOT_FOUND"))
                             (setf (neoment-room-encryption-checked-at room) (float-time))
                             (neoment-room-set-encryption room 'unencrypted)))
                       (neoment-client-mark-room-changed id))
                     (neoment-api--call-all (cdr entry)
                                            (neoment-room-encryption room)))))))
          (condition-case err
              (neoment-api-request
               'get (neoment-api-room-path id "state" "m.room.encryption" "")
               :timeout 60
               :callback answer)
            ;; The request did not start, or `C-g' was pressed meanwhile:
            ;; nobody may wait for it forever.
            ((error quit)
             (funcall answer (list :error (list :error (error-message-string
                                                        err)))))))))))

(defun neoment-api-send-refusal (room-id room)
  "Return why plaintext may not be sent to ROOM-ID now, or nil when it may.
It may only while ROOM is still its joined room and known to be
unencrypted."
  (if (not (and room (eq room (neoment-has-room room-id))))
      ;; Left, maybe joined again, or another account.
      "You are not in this room"
    (pcase (neoment-room-encryption room)
      ('unencrypted nil)
      ('encrypted neoment-encrypted-room-message)
      (_ neoment-encryption-unknown-message))))

(defconst neoment-api--synced-limit 60
  "Seconds after a sync response in which a room counts as unencrypted.
A long poll ends after 30 seconds, so a working sync is always recent.")

(defun neoment-api--recent-p (time)
  "Return non-nil when TIME, a `float-time' or nil, is not too long ago.
A clock that was set back makes it unknown."
  (and time (<= 0 (- (float-time) time) neoment-api--synced-limit)))

(defun neoment-api--synced-p ()
  "Return non-nil when a sync response was handled recently."
  (neoment-api--recent-p (neoment-client-synced-at neoment--client)))

(defun neoment-api-check-can-send (room-id callback)
  "Call CALLBACK with nil when plaintext may be sent to ROOM-ID.
Otherwise CALLBACK gets the text of the refusal.  Only a joined room
known to be unencrypted passes; an unknown encryption is fetched first,
see `neoment-api-with-room-encryption'.  Without a recent sync response a
room may have been encrypted meanwhile, so that is then unknown too."
  (let ((room (neoment-has-room room-id)))
    (if (null room)
        (funcall callback (neoment-api-send-refusal room-id nil))
      (unless (or (neoment-room-encrypted-p room) (neoment-api--synced-p))
        (setf (neoment-room-encryption room) nil))
      (neoment-api-with-room-encryption
       room
       (lambda (_encryption)
         (funcall callback (neoment-api-send-refusal room-id room)))))))

(defun neoment-api-send-guard (room-id refuse)
  "Return a `neoment-api-request' :send-function guarding ROOM-ID.
A request can wait for a token refresh, and is sent again after a new
token, so each time `neoment-api-send-refusal' is asked again, for the
room joined now.  The room may also have been encrypted during the wait
without Neoment knowing, when neither a sync response nor a check of its
encryption is recent.  A refused request is not sent: REFUSE is called
with the refusal instead of the callback of the request."
  (let ((room (neoment-has-room room-id)))
    (lambda (send)
      (let ((refusal
             (or (neoment-api-send-refusal room-id room)
                 (unless (or (neoment-api--synced-p)
                             (neoment-api--recent-p (neoment-room-encryption-checked-at room)))
                   neoment-encryption-unknown-message))))
        (if refusal
            (progn (neoment-http--safe-call refuse refusal) nil)
          (funcall send))))))

(defun neoment-api-send-event (room-id type content callback &optional txn-id)
  "Send an event of TYPE with CONTENT to ROOM-ID.
CALLBACK receives (:ok EVENT-ID) or (:error ERR).  TXN-ID is the
transaction id, by default a new one; the server ignores a repeated one.
The event is sent in plaintext: nothing is sent unless
`neoment-api-check-can-send' allows it, and still does whenever the
request is really sent; the refusal is then ERR.  Only this function and
`neoment-api-send-encrypted' send room events."
  (neoment-api-check-can-send
   room-id
   (lambda (refusal)
     (if refusal
         (funcall callback (list :error refusal))
       (condition-case err
           (neoment-api-request
            'put (neoment-api-room-path room-id "send" type
                                        (or txn-id (neoment-api-txn-id)))
            :json content
            :timeout 60
            :send-function (neoment-api-send-guard
                            room-id
                            (lambda (refusal) (funcall callback (list :error refusal))))
            :callback (lambda (result)
                        (funcall callback
                                 (if (plist-get result :error)
                                     result
                                   (list :ok (alist-get 'event_id
                                                        (plist-get result :ok)))))))
         ;; After a wait no caller is left to handle a request that
         ;; cannot start.
         (error (funcall callback (list :error (error-message-string err)))))))))

(defun neoment-api--encrypted-body-p (body)
  "Return non-nil when BODY is the JSON text of an encrypted content."
  (and (stringp body)
       (let ((content (ignore-errors (neoment-json-decode body))))
         (and (neoment-json--alist-p content)
              (stringp (alist-get 'ciphertext content))))))

(defun neoment-api-send-encrypted (room room-id body callback txn-id)
  "Send BODY, the JSON text of an encrypted content, to ROOM with ROOM-ID.
CALLBACK and TXN-ID are as in `neoment-api-send-event'.  BODY is sent as
it is, and only if it holds a ciphertext.  Nothing is sent once ROOM is
no longer the joined room, not even after a token refresh."
  (let ((left (list :error "You are not in this room")))
    (cond
     ((not (eq room (neoment-has-room room-id)))
      (funcall callback left))
     ((not (neoment-api--encrypted-body-p body))
      (funcall callback (list :error "The message was not encrypted")))
     (t
      (condition-case err
          (neoment-api-request
           'put (neoment-api-room-path room-id "send" "m.room.encrypted" txn-id)
           :body body
           :timeout 60
           :send-function (lambda (send)
                            (if (eq room (neoment-has-room room-id))
                                (funcall send)
                              (neoment-http--safe-call callback left)
                              nil))
           :callback (lambda (result)
                       (funcall callback
                                (if (plist-get result :error)
                                    result
                                  (list :ok (alist-get 'event_id
                                                       (plist-get result :ok)))))))
        (error (funcall callback (list :error (error-message-string err)))))))))

;;;;; Other events

(defun neoment-api-send-state (room-id type state-key content callback)
  "Send the state event of TYPE and STATE-KEY with CONTENT to ROOM-ID.
A nil CONTENT is sent as the empty object `{}'.  CALLBACK receives
\(:ok EVENT-ID) or (:error ERR)."
  (neoment-api-request
   'put (neoment-api-room-path room-id "state" type state-key)
   :json content
   :callback (lambda (result)
               (funcall callback
                        (if (plist-get result :error)
                            result
                          (list :ok (alist-get 'event_id (plist-get result :ok))))))))

(defun neoment-api-redact (room-id event-id reason callback)
  "Redact EVENT-ID in ROOM-ID with REASON and call CALLBACK."
  (neoment-api-request
   'put (neoment-api-room-path room-id "redact" event-id (neoment-api-txn-id))
   :json `((reason . ,(or reason "")))
   :callback callback))

(defun neoment-api--reason-body (reason)
  "Return the body of a report with REASON.
A nil or blank REASON gives nil, which a POST sends as `{}'."
  (and (stringp reason) (not (string-blank-p reason))
       `((reason . ,reason))))

(defun neoment-api-report-event (room-id event-id reason callback)
  "Report EVENT-ID in ROOM-ID to the homeserver admins with REASON.
A nil or empty REASON is left out.  CALLBACK receives the result."
  (neoment-api-request
   'post (neoment-api-room-path room-id "report" event-id)
   :json (neoment-api--reason-body reason)
   :callback callback))

(defun neoment-api-report-room (room-id reason callback)
  "Report ROOM-ID to the homeserver admins with REASON.
CALLBACK receives the result."
  (neoment-api-request
   'post (neoment-api-room-path room-id "report")
   :json (neoment-api--reason-body reason)
   :callback callback))

(defun neoment-api-report-user (user-id reason callback)
  "Report USER-ID to the homeserver admins with REASON.
CALLBACK receives the result."
  (neoment-api-request
   'post (concat "/_matrix/client/v3/users/" (neoment-api-encode user-id) "/report")
   :json (neoment-api--reason-body reason)
   :callback callback))

(defun neoment-api-set-read-markers (room-id markers &optional callback)
  "Set the read MARKERS of ROOM-ID, updating the local state first.
MARKERS is a plist with :fully-read, :read and :read-private event
ids.  CALLBACK, if non-nil, receives the result."
  (let ((room (neoment-has-room room-id))
        (fully-read (plist-get markers :fully-read))
        (read (or (plist-get markers :read) (plist-get markers :read-private))))
    (when room
      (when fully-read
        (neoment-room-set-fully-read room fully-read))
      (when read
        (let ((event-ts (neoment-room-event-timestamp room read)))
          (setf (neoment-room-read-receipt room)
                (append (list :event-id read
                              :ts (or event-ts (neoment--now-ms))
                              :is-local t)
                        (and event-ts (list :event-ts event-ts))))))
      (setf (neoment-room-unread room) nil))
    (neoment-api-request
     'post (neoment-api-room-path room-id "read_markers")
     :json (delq nil (list (and fully-read (cons 'm.fully_read fully-read))
                           (and (plist-get markers :read)
                                (cons 'm.read (plist-get markers :read)))
                           (and (plist-get markers :read-private)
                                (cons 'm.read.private
                                      (plist-get markers :read-private)))))
     :callback (or callback #'ignore))))

(defun neoment-api-send-receipt (room-id type event-id thread-id &optional callback)
  "Send the receipt of TYPE on EVENT-ID in the thread THREAD-ID of ROOM-ID.
TYPE is \"m.read\" or \"m.read.private\".  The current user's receipt
for THREAD-ID is stored locally first, so it is not sent again.  It
never changes the room's read receipt, fully read marker or unread
state.  CALLBACK, if non-nil, receives the result."
  (let ((room (neoment-has-room room-id)))
    (when room
      (let* ((all (neoment-room-receipts room))
             (users (or (gethash thread-id all)
                        (puthash thread-id (make-hash-table :test 'equal) all)))
             (event-ts (neoment-room-event-timestamp room event-id)))
        (puthash (neoment-user-id)
                 (append (list :event-id event-id :ts (neoment--now-ms) :is-local t)
                         (and event-ts (list :event-ts event-ts)))
                 users))))
  (neoment-api-request
   'post (neoment-api-room-path room-id "receipt" type event-id)
   :json `((thread_id . ,thread-id))
   :callback (or callback #'ignore)))

(defun neoment-api-set-typing (room-id typing)
  "Tell ROOM-ID that the user is typing, or stopped when TYPING is nil.
The server ends the notice by itself after 30 seconds, so errors are
ignored, also those signaled when starting the request."
  (ignore-errors
    (neoment-api-request
     'put (neoment-api-room-path room-id "typing" (neoment-user-id))
     :json (if typing '((typing . t) (timeout . 30000)) '((typing . :false)))
     :callback #'ignore)))

(defun neoment-api-server-name ()
  "Return the server name of the current user."
  (let ((user (neoment-user-id)))
    (if (and user (string-match ":\\(.+\\)\\'" user))
        (match-string 1 user)
      (url-host (url-generic-parse-url
                 (neoment-client-homeserver neoment--client))))))

(defun neoment-api--via (via)
  "Return the `via' query of a join or knock through the servers VIA.
The user's server and matrix.org come first."
  `((via . ,(delete-dups (append (list (neoment-api-server-name) "matrix.org")
                                 via)))))

(defun neoment-api-join (id-or-alias via callback)
  "Join the room ID-OR-ALIAS through the servers VIA.
CALLBACK receives (:ok ROOM-ID) or (:error ERR)."
  (neoment-api-request
   'post (concat "/_matrix/client/v3/join/" (neoment-api-encode id-or-alias))
   :query (neoment-api--via via)
   :callback (lambda (result)
               (if (plist-get result :error)
                   (funcall callback result)
                 (let ((room-id (alist-get 'room_id (plist-get result :ok))))
                   (when room-id
                     (remhash room-id (neoment-client-invited-rooms neoment--client)))
                   (funcall callback (list :ok room-id)))))))

(cl-defun neoment-api-public-rooms (&key server search since (limit 30) callback)
  "Request a page of the public room directory of SERVER.
SERVER nil is the user's own server.  SEARCH is a search term, left
out when nil or blank; SINCE is the page token of a following page,
left out when nil or empty.  LIMIT is the page size.  Rooms and spaces
are listed.  CALLBACK receives (:ok RESPONSE) or (:error ERR)."
  (let ((filter `(,@(and (stringp search) (not (string-empty-p (string-trim search)))
                         `((generic_search_term . ,search)))
                  (room_types . [:null "m.space"]))))
    (neoment-api-request
     'post "/_matrix/client/v3/publicRooms"
     :query (and server `((server . ,server)))
     :json `((limit . ,limit)
             ,@(and (stringp since) (not (string-empty-p since))
                    `((since . ,since)))
             (filter . ,filter))
     :callback callback)))

(cl-defun neoment-api-search-users (&key term (limit 20) callback)
  "Search the user directory of the homeserver for TERM.
LIMIT is the largest number of results.  CALLBACK receives
\(:ok RESPONSE) or (:error ERR); RESPONSE has `results', a list of
users with `user_id' and `display_name', and `limited', true when more
users matched."
  (neoment-api-request
   'post "/_matrix/client/v3/user_directory/search"
   :json `((search_term . ,term) (limit . ,limit))
   :callback callback))

(cl-defun neoment-api-search (&key term room-id order next-batch (limit 20) callback)
  "Search for messages matching TERM on the homeserver.
The search covers the joined room ROOM-ID, or every joined room when it
is nil.  ORDER is \"recent\" (newest first) or \"rank\" (most relevant
first), LIMIT the page size, and NEXT-BATCH the page token of a
following page, left out when nil.  Each result comes with the event
before it, the event after it and the profiles of their senders.
CALLBACK receives (:ok RESPONSE) or (:error ERR)."
  (neoment-api-request
   'post "/_matrix/client/v3/search"
   :query (and next-batch `((next_batch . ,next-batch)))
   :json `((search_categories
            . ((room_events
                . ((search_term . ,term)
                   (order_by . ,order)
                   (event_context . ((before_limit . 1) (after_limit . 1)
                                     (include_profile . t)))
                   (filter . ((limit . ,limit)
                              ,@(and room-id `((rooms . [,room-id]))))))))))
   :callback callback))

(defun neoment-api-knock (id-or-alias reason via callback)
  "Knock on the room ID-OR-ALIAS through the servers VIA.
REASON is sent when it is a non-empty string.  On success the room
is recorded as knocked, named ID-OR-ALIAS until sync names it; a
room already recorded (for example by sync) keeps its name.
CALLBACK receives (:ok ROOM-ID) or (:error ERR)."
  (neoment-api-request
   'post (concat "/_matrix/client/v3/knock/" (neoment-api-encode id-or-alias))
   :query (neoment-api--via via)
   ;; A POST without a body is sent as the empty object `{}'.
   :json (and (stringp reason) (not (string-empty-p reason))
              `((reason . ,reason)))
   :callback (lambda (result)
               (if (plist-get result :error)
                   (funcall callback result)
                 (let ((room-id (alist-get 'room_id (plist-get result :ok))))
                   (when (and (stringp room-id)
                              (not (neoment-room-knocked-p room-id)))
                     (neoment-client-set-knocked room-id id-or-alias))
                   (funcall callback (list :ok room-id)))))))

(defun neoment-api-room-summary (id-or-alias via callback)
  "Request the summary of the room ID-OR-ALIAS through the servers VIA.
CALLBACK receives (:ok SUMMARY), SUMMARY being the parsed object, or
\(:error ERR)."
  (neoment-api-request
   'get (concat "/_matrix/client/v1/room_summary/"
                (neoment-api-encode id-or-alias))
   :query (neoment-api--via via)
   :callback callback))

(defun neoment-api-timestamp-to-event (room-id ts dir callback)
  "Request the event of ROOM-ID closest to the millisecond timestamp TS.
DIR is \"f\" for the first event at or after TS, \"b\" for the last
one at or before it.  CALLBACK receives (:ok (EVENT-ID . EVENT-TS)) or
\(:error ERR), ERR passed unchanged."
  (neoment-api-request
   'get (concat "/_matrix/client/v1/rooms/" (neoment-api-encode room-id)
                "/timestamp_to_event")
   :query `((ts . ,(number-to-string ts)) (dir . ,dir))
   :callback (lambda (result)
               (if (plist-get result :error)
                   (funcall callback result)
                 (let* ((data (plist-get result :ok))
                        (event-id (alist-get 'event_id data)))
                   (if (stringp event-id)
                       (funcall callback
                                (list :ok (cons event-id
                                                (alist-get 'origin_server_ts data))))
                     (funcall callback
                              (list :error (list :error "No event in the answer")))))))))

(defun neoment-api-room-context (room-id event-id limit callback)
  "Request the timeline of ROOM-ID around the event EVENT-ID.
LIMIT is the number of events asked for around it.  Members are lazy
loaded, so the `state' of the answer names only the senders of its
events.  CALLBACK receives (:ok DATA) or (:error ERR), unchanged."
  (neoment-api-request
   'get (neoment-api-room-path room-id "context" event-id)
   :query `((limit . ,(number-to-string limit))
            (filter . "{\"lazy_load_members\":true}"))
   :callback callback))

(defun neoment-api-room-threads (room-id include from callback)
  "Request a page of the threads of ROOM-ID, newest activity first.
INCLUDE is \"all\" or \"participated\".  FROM, when non-nil, is the
`next_batch' token of the previous page.  The page has at most
`neoment-thread-page-size' threads.  CALLBACK receives (:ok DATA),
DATA holding `chunk' and maybe `next_batch', or (:error ERR)."
  (neoment-api-request
   'get (concat "/_matrix/client/v1/rooms/" (neoment-api-encode room-id) "/threads")
   :query `((include . ,include)
            (limit . ,(number-to-string neoment-thread-page-size))
            ,@(and from `((from . ,from))))
   :callback callback))

(defun neoment-api-thread-replies (room-id root-id from callback)
  "Request a page of the replies of the thread ROOT-ID of ROOM-ID.
The page is newest first and has at most `neoment-thread-page-size'
replies.  FROM, when non-nil, is the `next_batch' token of the
previous page.  CALLBACK receives (:ok DATA), DATA holding `chunk' and
maybe `next_batch', or (:error ERR)."
  (neoment-api-request
   'get (concat "/_matrix/client/v1/rooms/" (neoment-api-encode room-id)
                "/relations/" (neoment-api-encode root-id) "/m.thread")
   :query `((dir . "b")
            (limit . ,(number-to-string neoment-thread-page-size))
            ,@(and from `((from . ,from))))
   :callback callback))

(defun neoment-api-relations (room-id event-id rel-type from callback)
  "Request a page of the REL-TYPE relations of EVENT-ID in ROOM-ID.
The page has at most 50 events.  FROM, when non-nil, is the
`next_batch' token of the previous page.  CALLBACK receives (:ok DATA),
DATA holding `chunk' and maybe `next_batch', or (:error ERR)."
  (neoment-api-request
   'get (concat "/_matrix/client/v1/rooms/" (neoment-api-encode room-id)
                "/relations/" (neoment-api-encode event-id)
                "/" (neoment-api-encode rel-type))
   :query `((limit . "50")
            ,@(and from `((from . ,from))))
   :callback callback))

(defun neoment-api-resolve-alias (alias callback)
  "Resolve the room ALIAS to its room id.
CALLBACK receives (:ok (ROOM-ID . SERVERS)), SERVERS being the list of
servers aware of the room, or (:error ERR)."
  (neoment-api-request
   'get (concat "/_matrix/client/v3/directory/room/" (neoment-api-encode alias))
   :callback (lambda (result)
               (if (plist-get result :error)
                   (funcall callback result)
                 (let* ((data (plist-get result :ok))
                        (room-id (alist-get 'room_id data))
                        (servers (alist-get 'servers data)))
                   (if (stringp room-id)
                       (funcall callback
                                (list :ok (cons room-id
                                                (seq-filter #'stringp
                                                            (append servers nil)))))
                     (funcall callback
                              (list :error (list :error "No room id in the answer")))))))))

(defun neoment-api-leave (room-id callback)
  "Leave ROOM-ID and call CALLBACK.
M_FORBIDDEN counts as success.  On success the room is removed from the
client."
  (neoment-api-request
   'post (neoment-api-room-path room-id "leave")
   :callback (lambda (result)
               (let ((err (plist-get result :error)))
                 (if (and err (not (equal (plist-get err :errcode) "M_FORBIDDEN")))
                     (funcall callback result)
                   (neoment-remove-room room-id)
                   (funcall callback (list :ok nil)))))))

(defun neoment-api-forget (room-id callback)
  "Remove the left room ROOM-ID from the account's history.
CALLBACK receives the result, (:ok ...) or (:error ERR)."
  (neoment-api-request
   'post (neoment-api-room-path room-id "forget")
   :callback callback))

(defun neoment-api--left-rooms-filter (not-rooms)
  "Return the sync filter of the left rooms request, as an alist.
NOT-ROOMS, when non-nil, is the list of room ids left out of it."
  `((presence . ((not_types . ["*"])))
    (account_data . ((not_types . ["*"])))
    (room . ((include_leave . t)
             ,@(and not-rooms `((not_rooms . ,(vconcat not-rooms))))
             (account_data . ((not_types . ["*"])))
             (ephemeral . ((not_types . ["*"])))
             (state . ((lazy_load_members . t)
                       (types . ["m.room.name" "m.room.canonical_alias"
                                 "m.room.create" "m.room.join_rules"
                                 "m.room.member"])))
             (timeline . ((limit . 1)
                          (lazy_load_members . t)
                          (types . ["m.room.member"])))))))

(defun neoment-api-left-rooms (not-rooms callback)
  "Request the rooms the user left with a one-off sync.
The sync has no `since', so the server returns the left rooms that
were not forgotten, and `set_presence=offline', so the user's presence
is not changed.  NOT-ROOMS, when non-nil, is the list of room ids left
out of the response.  The response is not applied to the client.
CALLBACK receives (:ok RESPONSE) or (:error ERR)."
  (neoment-api-request
   'get "/_matrix/client/v3/sync"
   :query `((filter . ,(neoment-json-encode
                        (neoment-api--left-rooms-filter not-rooms)))
            (set_presence . "offline")
            (timeout . "0"))
   :timeout 120
   :callback callback))

(defun neoment-api-set-tag (room-id tag add callback)
  "Add (when ADD) or remove TAG on ROOM-ID and call CALLBACK."
  (neoment-api-request
   (if add 'put 'delete)
   (format "/_matrix/client/v3/user/%s/rooms/%s/tags/%s"
           (neoment-api-encode (neoment-user-id)) (neoment-api-encode room-id)
           (neoment-api-encode tag))
   :json (and add '((order . 0)))
   :callback callback))

(defun neoment-api-set-room-account-data (room-id type content callback)
  "Set the room account data TYPE of ROOM-ID to CONTENT.
CONTENT is an alist encoded as the JSON body.  CALLBACK receives the
result, (:ok ...) or (:error ERR)."
  (neoment-api-request
   'put
   (format "/_matrix/client/v3/user/%s/rooms/%s/account_data/%s"
           (neoment-api-encode (neoment-user-id)) (neoment-api-encode room-id)
           (neoment-api-encode type))
   :json content
   :callback callback))

(defun neoment-api--account-data-path (type)
  "Return the path of the global account data TYPE of the user."
  (format "/_matrix/client/v3/user/%s/account_data/%s"
          (neoment-api-encode (neoment-user-id)) (neoment-api-encode type)))

(defun neoment-api-set-account-data (type content callback)
  "Set the global account data TYPE of the user to CONTENT.
CONTENT is an alist encoded as the JSON body.  CALLBACK receives the
result, (:ok ...) or (:error ERR)."
  (neoment-api-request
   'put (neoment-api--account-data-path type)
   :json content
   :callback callback))

(defun neoment-api-get-account-data (type callback)
  "Fetch the global account data TYPE of the user.
CALLBACK receives (:ok CONTENT), (:ok nil) when the server has no such
data (404 M_NOT_FOUND), or (:error ERR)."
  (neoment-api-request
   'get (neoment-api--account-data-path type)
   :callback (lambda (result)
               (let ((err (plist-get result :error)))
                 (funcall callback
                          (if (and err (equal (plist-get err :errcode) "M_NOT_FOUND"))
                              (list :ok nil)
                            result))))))

(defconst neoment-api-encryption-event
  '((type . "m.room.encryption")
    (state_key . "")
    (content . ((algorithm . "m.megolm.v1.aes-sha2"))))
  "State event that makes a new room encrypted, for its `initial_state'.")

(defun neoment-api-create-room (options callback)
  "Create a room with OPTIONS, the alist sent as the `createRoom' body.
CALLBACK receives (:ok ROOM-ID) or (:error ERR).  An answer without a
room id is an error."
  (neoment-api-request
   'post "/_matrix/client/v3/createRoom"
   :json options
   :callback (lambda (result)
               (if (plist-get result :error)
                   (funcall callback result)
                 (let ((room-id (alist-get 'room_id (plist-get result :ok))))
                   (funcall callback
                            (if (stringp room-id)
                                (list :ok room-id)
                              (list :error
                                    (list :error "No room id in the answer")))))))))

(defun neoment-api--membership (room-id action user-id reason callback)
  "Send the membership ACTION for USER-ID in ROOM-ID and call CALLBACK.
ACTION is \"invite\", \"kick\", \"ban\" or \"unban\".  REASON is sent
only when it is a non-empty string.  CALLBACK receives (:ok DATA) or
\(:error ERR)."
  (neoment-api-request
   'post (neoment-api-room-path room-id action)
   :json (append `((user_id . ,user-id))
                 (and (stringp reason) (not (string-empty-p reason))
                      `((reason . ,reason))))
   :callback callback))

(defun neoment-api-invite (room-id user-id callback)
  "Invite USER-ID to ROOM-ID and call CALLBACK with the result."
  (neoment-api--membership room-id "invite" user-id nil callback))

(defun neoment-api-kick (room-id user-id reason callback)
  "Kick USER-ID from ROOM-ID with REASON and call CALLBACK.
An empty or nil REASON is not sent."
  (neoment-api--membership room-id "kick" user-id reason callback))

(defun neoment-api-ban (room-id user-id reason callback)
  "Ban USER-ID from ROOM-ID with REASON and call CALLBACK.
An empty or nil REASON is not sent."
  (neoment-api--membership room-id "ban" user-id reason callback))

(defun neoment-api-unban (room-id user-id callback)
  "Unban USER-ID in ROOM-ID and call CALLBACK with the result."
  (neoment-api--membership room-id "unban" user-id nil callback))

(defun neoment-api-set-room-visibility (room-id visibility callback)
  "Set the visibility of ROOM-ID in the room directory of the server.
VISIBILITY is \"public\" to publish the room, \"private\" to remove
it.  CALLBACK receives the result."
  (neoment-api-request
   'put (concat "/_matrix/client/v3/directory/list/room/"
                (neoment-api-encode room-id))
   :json `((visibility . ,visibility))
   :callback callback))

(defun neoment-api-room-visibility (room-id callback)
  "Fetch the visibility of ROOM-ID in the room directory of the server.
CALLBACK receives the result, whose `visibility' is \"public\" or
\"private\"."
  (neoment-api-request
   'get (concat "/_matrix/client/v3/directory/list/room/"
                (neoment-api-encode room-id))
   :callback callback))

(defun neoment-api-room-aliases (room-id callback)
  "Fetch the local addresses of ROOM-ID.
CALLBACK receives the result, whose `aliases' lists them."
  (neoment-api-request
   'get (neoment-api-room-path room-id "aliases")
   :callback callback))

(defun neoment-api-create-alias (alias room-id callback)
  "Create the room address ALIAS pointing to ROOM-ID.
CALLBACK receives the result."
  (neoment-api-request
   'put (concat "/_matrix/client/v3/directory/room/" (neoment-api-encode alias))
   :json `((room_id . ,room-id))
   :callback callback))

(defun neoment-api-delete-alias (alias callback)
  "Delete the room address ALIAS.
CALLBACK receives the result."
  (neoment-api-request
   'delete (concat "/_matrix/client/v3/directory/room/" (neoment-api-encode alias))
   :callback callback))

(defun neoment-api-room-members (room-id memberships callback)
  "Fetch the member events of ROOM-ID whose membership is in MEMBERSHIPS.
MEMBERSHIPS is a list such as (\"invite\" \"ban\"); one request is sent
for each.  CALLBACK is called once, when every request has answered:
with (:ok EVENTS), EVENTS being the `m.room.member' events of all the
answers in the order of MEMBERSHIPS, or with (:error ERR), ERR being
the error of the first request that failed."
  (let* ((pending (length memberships))
         (answers (make-vector pending nil))
         error)
    (if (zerop pending)
        (funcall callback (list :ok nil))
      (seq-do-indexed
       (lambda (membership index)
         (neoment-api-request
          'get (neoment-api-room-path room-id "members")
          :query `((membership . ,membership))
          :timeout 60
          :callback
          (lambda (result)
            (if-let* ((err (plist-get result :error)))
                (unless error (setq error err))
              (let ((chunk (alist-get 'chunk (plist-get result :ok))))
                (aset answers index (and (listp chunk) chunk))))
            (setq pending (1- pending))
            (when (zerop pending)
              (funcall callback
                       (if error
                           (list :error error)
                         (list :ok (apply #'append (append answers nil)))))))))
       memberships))))

(defun neoment-api-create-dm (user-id encrypted callback)
  "Create a direct message room with USER-ID, encrypted when ENCRYPTED.
CALLBACK receives (:ok ROOM-ID) or (:error ERR)."
  (neoment-api-create-room
   `((invite . [,user-id]) (is_direct . t) (preset . "trusted_private_chat")
     ,@(and encrypted `((initial_state . [,neoment-api-encryption-event]))))
   callback))

(defun neoment-api-capabilities (callback)
  "Read the capabilities of the homeserver.
CALLBACK receives (:ok CAPABILITIES), the parsed `capabilities' object,
or (:error ERR)."
  (neoment-api-request
   'get "/_matrix/client/v3/capabilities"
   :callback (lambda (result)
               (funcall callback
                        (if (plist-get result :error)
                            result
                          (list :ok (alist-get 'capabilities
                                               (plist-get result :ok))))))))

(defun neoment-api-upgrade-room (room-id new-version callback)
  "Upgrade ROOM-ID to the room version NEW-VERSION.
CALLBACK receives (:ok REPLACEMENT-ROOM-ID) or (:error ERR).  An
answer without a replacement room is an error."
  (neoment-api-request
   'post (neoment-api-room-path room-id "upgrade")
   :json `((new_version . ,new-version))
   :callback (lambda (result)
               (if (plist-get result :error)
                   (funcall callback result)
                 (let ((room (alist-get 'replacement_room (plist-get result :ok))))
                   (funcall callback
                            (if (stringp room)
                                (list :ok room)
                              (list :error
                                    (list :error "No replacement room in the answer")))))))))

(defun neoment-api-devices (callback)
  "Fetch the sessions (devices) of the account.
CALLBACK receives the result, whose `devices' lists them."
  (neoment-api-request 'get "/_matrix/client/v3/devices" :callback callback))

(defun neoment-api-rename-device (device-id name callback)
  "Set the display name of the session DEVICE-ID to NAME.
CALLBACK receives the result."
  (neoment-api-request
   'put (concat "/_matrix/client/v3/devices/" (neoment-api-encode device-id))
   :json `((display_name . ,name))
   :callback callback))

(defun neoment-api-account-3pids (callback)
  "Fetch the third-party IDs (email addresses, phone numbers) of the account.
CALLBACK receives the result, whose `threepids' lists them."
  (neoment-api-request 'get "/_matrix/client/v3/account/3pid" :callback callback))

(defun neoment-api-request-email-token (client-secret email send-attempt callback)
  "Ask the server to send a validation link to EMAIL.
CLIENT-SECRET identifies the validation session and SEND-ATTEMPT is
its attempt number.  CALLBACK receives the result, whose `sid' names
the validation session."
  (neoment-api-request
   'post "/_matrix/client/v3/account/3pid/email/requestToken"
   :json `((client_secret . ,client-secret)
           (email . ,email)
           (send_attempt . ,send-attempt))
   :callback callback))

(defun neoment-api-delete-3pid (medium address callback)
  "Remove the third-party ID ADDRESS of MEDIUM from the account.
CALLBACK receives the result."
  (neoment-api-request
   'post "/_matrix/client/v3/account/3pid/delete"
   :json `((medium . ,medium) (address . ,address))
   :callback callback))

(provide 'neoment-http)
;;; neoment-http.el ends here
