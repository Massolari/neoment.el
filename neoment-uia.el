;;; neoment-uia.el --- User-Interactive Authentication  -*- lexical-binding: t; -*-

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

;; Matrix User-Interactive Authentication for requests that need the
;; user to prove who they are again, such as logging out other
;; sessions.  `neoment-uia-request' sends a request; when the server
;; answers 401 with `flows', it completes one stage of a supported
;; flow (password or SSO fallback) and sends the request again with an
;; `auth' object.  No secret is stored.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'url-util)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-auth)

(defvar neoment-uia-stage-functions
  '(("m.login.password" . neoment-uia--password-stage)
    ("m.login.sso" . neoment-uia--sso-stage))
  "Functions completing the supported authentication stages.
Each element is (STAGE . FUNCTION).  FUNCTION is called from the
command loop with the session id, a function CONTINUE and a function
CANCEL.  It calls CONTINUE with the `auth' alist to send, and
optionally a function called with no argument once the reply to that
request arrived, or CANCEL with no argument when the user gave up.")

(defconst neoment-uia-canceled
  '(:error (:error "Operation canceled" :canceled t))
  "Result passed to the callback when the user cancels authentication.")

(defun neoment-uia--fail (message)
  "Return an error result with MESSAGE."
  (list :error (list :status 401 :error message)))

(defun neoment-uia--strings (value)
  "Return the strings of the list VALUE, or nil when it is not a list."
  (and (listp value) (seq-filter #'stringp value)))

(defconst neoment-uia--stage-labels
  '(("m.login.password" . "Password")
    ("m.login.sso" . "Single Sign-On"))
  "Names of the stages shown when the user picks how to authenticate.")

(defun neoment-uia--next-stages (flows completed)
  "Return the distinct next stages of the usable flows of FLOWS.
A flow is usable when all its stages are in
`neoment-uia-stage-functions', it starts with the stages COMPLETED and
it has a stage left.  Its next stage is the one after COMPLETED.  The
stages are in the server's order of the flows."
  (delete-dups
   (delq nil
         (mapcar
          (lambda (flow)
            (let ((stages (and (listp flow)
                               (neoment-uia--strings (alist-get 'stages flow)))))
              (and stages
                   (cl-every (lambda (s) (assoc s neoment-uia-stage-functions)) stages)
                   (> (length stages) (length completed))
                   (equal (seq-take stages (length completed)) completed)
                   (nth (length completed) stages))))
          flows))))

(defun neoment-uia--stage-label (stage)
  "Return the name of STAGE shown to the user."
  (or (cdr (assoc stage neoment-uia--stage-labels)) stage))

(defun neoment-uia--pick-stage (stages)
  "Return the stage of STAGES to run, or nil when the user gave up.
With one stage it is returned without asking; otherwise the user picks
one with `completing-read', the first being the default."
  (if (null (cdr stages))
      (car stages)
    (let* ((choices (mapcar (lambda (s) (cons (neoment-uia--stage-label s) s))
                            stages))
           (answer (condition-case nil
                       (completing-read "Authenticate with: " choices nil t nil nil
                                        (caar choices))
                     (quit nil))))
      (cdr (assoc answer choices)))))

(defun neoment-uia--offered-stages (flows)
  "Return the distinct stages named in FLOWS, in order."
  (delete-dups
   (apply #'append
          (mapcar (lambda (flow)
                    (and (listp flow)
                         (neoment-uia--strings (alist-get 'stages flow))))
                  flows))))

(defun neoment-uia-request (method path json callback)
  "Send METHOD to PATH with JSON, completing User-Interactive Auth.
The request is first sent without `auth'.  When the server asks for
authentication, a stage of a supported flow is completed and the
request is sent again with an `auth' object.  CALLBACK receives
\(:ok DATA) or (:error ERR) as with `neoment-api-request'; when the
user cancels, ERR is (:error \"Operation canceled\" :canceled t)."
  (neoment-uia--send method path json nil nil callback))

(defun neoment-uia--send (method path json auth previous callback)
  "Send METHOD to PATH with JSON and AUTH, and handle the reply.
AUTH is the `auth' alist, or nil for the first request.  PREVIOUS is
the `completed' list of the reply that asked for AUTH.  CALLBACK is as
in `neoment-uia-request'."
  (neoment-api-request
   method path
   :json (if auth (append json (list (cons 'auth auth))) json)
   :callback
   (lambda (result)
     (neoment-uia--handle method path json auth previous callback result))))

(defun neoment-uia--handle (method path json auth previous callback result)
  "Handle RESULT of a request sent with AUTH.
METHOD, PATH, JSON, PREVIOUS and CALLBACK are as in `neoment-uia--send'."
  (let* ((err (plist-get result :error))
         (data (and (listp err) (plist-get err :data)))
         (flows (and (eql (plist-get err :status) 401) (listp data)
                     (alist-get 'flows data))))
    (if (not (and flows (listp flows)))
        (funcall callback result)
      (let ((completed (neoment-uia--strings (alist-get 'completed data)))
            (session (alist-get 'session data)))
        (cond
         ((and auth (plist-get err :errcode))
          (funcall callback result))
         ((and auth (<= (length completed) (length previous)))
          (funcall callback (neoment-uia--fail "Authentication was not completed")))
         (t
          (let ((stages (neoment-uia--next-stages flows completed)))
            (if (null stages)
                (funcall callback
                         (neoment-uia--fail
                          (concat "The server asks for an authentication this client does not support: "
                                  (string-join (neoment-uia--offered-stages flows) ", "))))
              (neoment-uia--run-stage
               stages session
               (lambda (new-auth &optional after)
                 (neoment-uia--send method path json new-auth completed
                                    (lambda (reply)
                                      (when after (funcall after))
                                      (funcall callback reply))))
               (lambda () (funcall callback neoment-uia-canceled)))))))))))

(defun neoment-uia--run-stage (stages session continue cancel)
  "Run the function of one of STAGES for SESSION from the command loop.
With several STAGES the user picks one first (see
`neoment-uia--pick-stage'); giving up calls CANCEL.  CONTINUE and
CANCEL are passed to the stage function.  Nothing happens, and neither
is called, when the client changed before the stage starts or ends."
  (let ((client neoment--client))
    (neoment--defer
     (lambda ()
       (when (eq client neoment--client)
         (let ((stage (neoment-uia--pick-stage stages)))
           (cond
            ((not (eq client neoment--client)))
            ((null stage) (funcall cancel))
            (t
             (funcall (cdr (assoc stage neoment-uia-stage-functions))
                      session
                      (lambda (auth &optional after)
                        (when (eq client neoment--client)
                          (funcall continue auth after)))
                      (lambda ()
                        (when (eq client neoment--client)
                          (funcall cancel))))))))))))

;;;; Stages

(defun neoment-uia--password-stage (session continue cancel)
  "Ask for the password and CONTINUE with it for SESSION.
An empty answer or \\[keyboard-quit] calls CANCEL.  The password is
cleared once the reply to the request carrying it arrived; when the
client is reset before that, it is left to garbage collection."
  (let* ((user (neoment-user-id))
         (password (condition-case nil
                       (read-passwd (format "Password for %s: " user))
                     (quit nil))))
    (if (or (null password) (string-empty-p password))
        (funcall cancel)
      (funcall continue
               `((type . "m.login.password")
                 (identifier . ((type . "m.id.user") (user . ,user)))
                 (password . ,password)
                 ,@(and session `((session . ,session))))
               (lambda () (clear-string password))))))

(defun neoment-uia-sso-url (session)
  "Return the SSO fallback URL of SESSION on the current homeserver."
  (concat (neoment-client-homeserver neoment--client)
          "/_matrix/client/v3/auth/m.login.sso/fallback/web?session="
          (url-hexify-string (or session ""))))

(defun neoment-uia--sso-stage (session continue cancel)
  "Open the SSO fallback page of SESSION, then CONTINUE or CANCEL.
Over SSH, or when the browser cannot be opened, the URL is shown
instead and copied to the kill ring, so it stays reachable once the
confirmation prompt replaces the message.  The user confirms in Emacs
once done."
  (let ((url (neoment-uia-sso-url session)))
    (if (neoment-auth-remote-session-p)
        (progn
          (kill-new url)
          (neoment-notify--message
           (concat "Open this URL in your browser to authenticate"
                   " (copied to the kill ring):\n" url)))
      (condition-case err
          (progn (browse-url url)
                 (neoment-notify--message "Authenticate in the browser, then confirm here"))
        (error
         (kill-new url)
         (neoment-notify--message
          (format (concat "Could not open the browser (%s). Open this URL to authenticate"
                          " (copied to the kill ring):\n%s")
                  (error-message-string err) url)
          'warn))))
    (if (condition-case nil
            (y-or-n-p "Finished authenticating in the browser? ")
          (quit nil))
        (funcall continue `((session . ,session)))
      (funcall cancel))))

(provide 'neoment-uia)
;;; neoment-uia.el ends here
