;;; neoment-crypto-install.el --- Install the encryption helper of Neoment  -*- lexical-binding: t; -*-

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

;; `neoment-crypto-install' downloads a built `neoment-crypto' from the
;; releases of the repository into neoment/bin/, where
;; `neoment-crypto-program-file' finds it.
;;
;; It is a sequence of callbacks: the list of releases, the question to
;; the user, the checksums, the program.  Nothing here runs unless the
;; user calls the command, and only the list is requested before the
;; answer.  `neoment-crypto-install--current' belongs to one installation;
;; each step does nothing when its own is no longer the current one.
;;
;; The tag of a release is crypto-v0.PROTOCOL.N, so it tells whether
;; Neoment can use the helper.  The checksum finds a damaged download; it
;; does not protect against someone who can publish releases.

;;; Code:

(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-crypto)
(require 'neoment-notify)
(require 'neoment-storage)
(require 'neoment-sync)

(defconst neoment-crypto-install--repository "Massolari/neoment.el"
  "GitHub repository with the releases of the encryption helper.")

(defconst neoment-crypto-install--targets
  '((gnu/linux "x86_64" "x86_64-unknown-linux-musl")
    (gnu/linux "aarch64" "aarch64-unknown-linux-musl")
    (darwin "x86_64" "x86_64-apple-darwin")
    (darwin "aarch64" "aarch64-apple-darwin")
    (darwin "arm64" "aarch64-apple-darwin")
    (windows-nt "x86_64" "x86_64-pc-windows-msvc"))
  "Targets in .github/workflows/crypto-release.yml that Emacs can use.
Each element is (SYSTEM-TYPE ARCHITECTURE TARGET), ARCHITECTURE being the
first part of `system-configuration'.")

(defvar neoment-crypto-install--current nil
  "The running installation, a list (DIRECTORY), or nil.
DIRECTORY has its downloads, and is nil before the first one.")

;;;; What to install

(defun neoment-crypto-install--program ()
  "Return the name of the released program for this Emacs, or nil."
  (let ((architecture (car (split-string system-configuration "-"))))
    (when-let* ((target (seq-find (lambda (target)
                                    (and (eq (nth 0 target) system-type)
                                         (equal (nth 1 target) architecture)))
                                  neoment-crypto-install--targets)))
      (concat "neoment-crypto-" (nth 2 target)
              (and (eq system-type 'windows-nt) ".exe")))))

(defun neoment-crypto-install--version (releases)
  "Return the highest version in RELEASES that Neoment can use, or nil.
RELEASES is the parsed answer of GitHub."
  (let ((regexp (format "\\`crypto-v\\(0\\.%d\\.[0-9]+\\)\\'"
                        neoment-crypto-protocol-version))
        (best nil))
    (dolist (release (and (listp releases) releases) best)
      (let* ((release (and (neoment-json--alist-p release) release))
             (tag (alist-get 'tag_name release)))
        (when (and (stringp tag)
                   (not (neoment-json-true-p (alist-get 'prerelease release)))
                   (string-match regexp tag))
          (let ((version (match-string 1 tag)))
            (when (or (null best) (version< best version))
              (setq best version))))))))

(defun neoment-crypto-install--checksum (checksums program)
  "Return the SHA-256 of PROGRAM in the text CHECKSUMS, or nil."
  (let ((case-fold-search nil))
    (when (string-match (concat "^\\([[:xdigit:]]\\{64\\}\\) [ *]"
                                (regexp-quote program) "\r?$")
                        checksums)
      (downcase (match-string 1 checksums)))))

;;;; Steps

(defun neoment-crypto-install--end (&optional reason)
  "End the running installation and delete its downloads.
With REASON, say that it failed because of that."
  (when-let* ((install neoment-crypto-install--current))
    (setq neoment-crypto-install--current nil)
    (when (car install)
      (ignore-errors (delete-directory (car install) t))))
  (when reason
    (neoment-notify--error (concat "Could not install the encryption helper: " reason))))

;; The callbacks of its requests never come after a shutdown.
(add-hook 'neoment-http-shutdown-hook #'neoment-crypto-install--end)

(defun neoment-crypto-install--step (install function &rest args)
  "Call FUNCTION with INSTALL and ARGS if INSTALL is still the current one.
An error ends the installation, and so does `C-g', which still quits."
  (when (eq install neoment-crypto-install--current)
    (condition-case err
        (apply function install args)
      (error (neoment-crypto-install--end (error-message-string err)))
      (quit
       (neoment-crypto-install--end)
       (signal (car err) (cdr err))))))

(defun neoment-crypto-install--request (install next &rest args)
  "Send the `neoment-http-request' ARGS, as a step of INSTALL.
NEXT is called with INSTALL and the response.  A failure ends the
installation."
  (apply #'neoment-http-request
         :callback (lambda (result)
                     (neoment-crypto-install--step
                      install
                      (lambda (install)
                        (if-let* ((err (plist-get result :error)))
                            (neoment-crypto-install--end (neoment-http-error-message err))
                          (funcall next install (plist-get result :ok))))))
         args))

(defun neoment-crypto-install--choose (install program releases)
  "Choose one of RELEASES and ask whether to download its PROGRAM.
INSTALL is the running installation."
  (if-let* ((version (neoment-crypto-install--version releases)))
      ;; The question must not be asked in the callback of a request.
      (run-at-time 0 nil #'neoment-crypto-install--step
                   install #'neoment-crypto-install--confirm program version)
    (neoment-crypto-install--end
     (format "there is no release for protocol %d, see \"Encryption helper\" in the README"
             neoment-crypto-protocol-version))))

(defun neoment-crypto-install--confirm (install program version)
  "Ask whether to download PROGRAM of VERSION, and do it after a yes.
INSTALL is the running installation."
  (let* ((base (format "https://github.com/%s/releases/download/crypto-v%s/"
                       neoment-crypto-install--repository version))
         (url (concat base program)))
    (if (active-minibuffer-window)
        (progn
          (neoment-crypto-install--end)
          (neoment-notify--message
           "Installation of the encryption helper cancelled: minibuffer is busy"))
      (let ((answer (let ((inhibit-quit nil)) ; timers inhibit quitting
                      (neoment-crypto--ask
                       (format "Download the encryption helper %s from %s? " version url)))))
        ;; Neoment may have been quit during the question.
        (when (eq install neoment-crypto-install--current)
          (if (not answer)
              (neoment-crypto-install--end)
            (neoment-crypto-install--request
             install
             (lambda (install checksums)
               (if-let* ((checksum (neoment-crypto-install--checksum checksums program)))
                   (neoment-crypto-install--download install url version checksum)
                 (neoment-crypto-install--end
                  (format "the release has no checksum for %s" program))))
             :url (concat base "SHA256SUMS") :as 'string :timeout 30)))))))

(defun neoment-crypto-install--download (install url version checksum)
  "Download the program of VERSION from URL and install it.
INSTALL is the running installation.  The SHA-256 of the program has to
be CHECKSUM."
  (let ((bin (file-name-directory (neoment-crypto-installed-file)))
        file)
    (neoment-storage--ensure-private-dir bin)
    ;; On the same file system as the program it replaces.
    (setcar install (make-temp-file (expand-file-name "download-" bin) t))
    (setq file (expand-file-name "neoment-crypto" (car install)))
    (neoment-crypto-install--request
     install
     (lambda (_install _file)
       (if (equal (secure-hash 'sha256 (neoment-http--file-bytes file)) checksum)
           (neoment-crypto-install--replace file version)
         (neoment-crypto-install--end "the checksum of the download is wrong")))
     :url url :as 'file :output-file file :timeout 600)))

(defun neoment-crypto-install--replace (file version)
  "Make FILE, of VERSION, the installed helper, and start it when sync runs."
  (set-file-modes file #o700)
  (neoment-crypto-stop)
  (let ((failure (condition-case err
                     (progn (rename-file file (neoment-crypto-installed-file) t) nil)
                   (error (error-message-string err)))))
    (neoment-crypto-install--end failure)
    (unless failure
      (neoment-notify--messagef "Encryption helper %s installed" version)))
  ;; After a failure this is the old one.
  (when neoment-sync--running
    (neoment-crypto-start)))

;;;###autoload
(defun neoment-crypto-install ()
  "Download the encryption helper from GitHub and install it.
The newest release that this version of Neoment can use is taken, after a
question with its URL.  The program goes to the directory neoment/bin/
in `user-emacs-directory', and is started at once when sync runs."
  (interactive)
  (unless (neoment-crypto-default-program-p)
    (user-error "The installed helper would not be used, since neoment-crypto-program is %S"
                neoment-crypto-program))
  (let ((program (neoment-crypto-install--program)))
    (unless program
      (user-error "No encryption helper is released for %s, see the README to build it"
                  system-configuration))
    (when neoment-crypto-install--current
      (user-error "The encryption helper is already being installed"))
    (let ((install (list nil)))
      (setq neoment-crypto-install--current install)
      (neoment-notify--message "Looking for the encryption helper on GitHub…")
      (neoment-crypto-install--step
       install #'neoment-crypto-install--request
       (lambda (install releases)
         (neoment-crypto-install--choose install program releases))
       :url (format "https://api.github.com/repos/%s/releases"
                    neoment-crypto-install--repository)
       :query '((per_page . 100)) :timeout 30))))

(provide 'neoment-crypto-install)
;;; neoment-crypto-install.el ends here
