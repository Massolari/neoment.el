;;; neoment-permalink.el --- Open Matrix permalinks in Neoment  -*- lexical-binding: t; -*-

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

;; Matrix permalinks name a room, and optionally a message of it:
;; matrix.to links (https://matrix.to/#/!room:server/$event?via=server)
;; and `matrix:' URIs (matrix:roomid/room:server/e/event?via=server).
;; They open in Neoment: a joined room goes to the message, or opens,
;; and a room the user is not in is offered to join first, through the
;; link's servers.  User links are not permalinks.

;;; Code:

(require 'subr-x)
(require 'url-util)
(require 'thingatpt)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-room)

;;;; Parsing

(defconst neoment-permalink--matrix-to-regexp
  "\\`https?://matrix\\.to/#/\\(.*\\)\\'"
  "Regexp matching a matrix.to link; group 1 is its fragment after `#/'.")

(defconst neoment-permalink--uri-regexp
  "matrix:\\(?:roomid\\|r\\)/[^][ \t\n<>\"'()]+"
  "Regexp matching a `matrix:' URI to a room or a message in text.")

(defun neoment-permalink--query-via (query)
  "Return the values of the `via' parameters of the QUERY string, in order."
  (delq nil
        (mapcar (lambda (param)
                  (when (string-prefix-p "via=" param)
                    (let ((server (url-unhex-string (substring param 4) t)))
                      (and (not (string-empty-p server))
                           (decode-coding-string server 'utf-8)))))
                (and query (split-string query "&" t)))))

(defun neoment-permalink--unhex (part)
  "Return PART of a link, percent-decoded as UTF-8."
  (decode-coding-string (url-unhex-string part t) 'utf-8))

(defun neoment-permalink--valid-room-p (room)
  "Return non-nil when ROOM is a room id or a room alias."
  (or (string-match-p "\\`![^ \t\n/]+\\'" room)
      (string-match-p "\\`#[^ \t\n:/]+:[^ \t\n/]+\\'" room)))

(defun neoment-permalink--result (room event via)
  "Return the permalink plist of ROOM, EVENT and VIA, or nil.
ROOM must be a room id or an alias, and EVENT nil or an event id."
  (when (and (neoment-permalink--valid-room-p room)
             (or (null event) (string-match-p "\\`\\$[^ \t\n/]+\\'" event)))
    (list :room room :event event :via via)))

(defun neoment-permalink--parse-matrix-to (fragment)
  "Return the permalink of the matrix.to FRAGMENT, the text after `#/'."
  (let* ((split (string-search "?" fragment))
         (path (if split (substring fragment 0 split) fragment))
         (query (and split (substring fragment (1+ split))))
         (parts (mapcar #'neoment-permalink--unhex (split-string path "/")))
         (room (car parts))
         (event (and (cadr parts) (not (string-empty-p (cadr parts))) (cadr parts))))
    (when (and room (string-match-p "\\`[!#]" room))
      (neoment-permalink--result room event (neoment-permalink--query-via query)))))

(defun neoment-permalink--parse-uri (rest)
  "Return the permalink of a `matrix:' URI whose text after `matrix:' is REST."
  (let* ((split (string-search "?" rest))
         (path (if split (substring rest 0 split) rest))
         (query (and split (substring rest (1+ split))))
         (parts (mapcar #'neoment-permalink--unhex (split-string path "/")))
         (sigil (pcase (car parts) ("roomid" "!") ("r" "#")))
         (room (cadr parts)))
    (when (and sigil room (not (string-empty-p room))
               (or (null (cddr parts))
                   (and (equal (nth 2 parts) "e")
                        (nth 3 parts) (not (string-empty-p (nth 3 parts)))
                        (null (nthcdr 4 parts)))))
      (neoment-permalink--result (concat sigil room)
                                 (and (nth 3 parts) (concat "$" (nth 3 parts)))
                                 (neoment-permalink--query-via query)))))

(defun neoment-permalink-parse (url)
  "Return the Matrix permalink URL as a plist, or nil when it is not one.
The plist is (:room ROOM :event EVENT :via SERVERS): ROOM is a room id
or alias, EVENT an event id or nil, and SERVERS the `via' servers of
the link, in order.  matrix.to links and `matrix:' URIs to rooms and
messages are permalinks; user links and any other URL are not."
  (when (stringp url)
    (let ((url (string-trim url)))
      (cond
       ((string-match neoment-permalink--matrix-to-regexp url)
        (neoment-permalink--parse-matrix-to (match-string 1 url)))
       ((string-prefix-p "matrix:" url)
        (neoment-permalink--parse-uri (substring url (length "matrix:"))))))))

;;;; Opening

(defun neoment-permalink--joined (room)
  "Return the id of the joined room ROOM, a room id or an alias, or nil."
  (if (string-prefix-p "!" room)
      (and (neoment-has-room room) room)
    (neoment-room--joined-id room)))

(defun neoment-permalink--go (room-id event)
  "Go to EVENT of the joined room ROOM-ID, or open it when EVENT is nil."
  (if event
      (neoment-room-goto-event room-id event)
    (neoment-rooms-open-room room-id)))

(defun neoment-permalink--open (link)
  "Open the permalink LINK, a plist from `neoment-permalink-parse'."
  (let* ((room (plist-get link :room))
         (event (plist-get link :event))
         (via (plist-get link :via))
         (joined (neoment-permalink--joined room)))
    (cond
     (joined (neoment-permalink--go joined event))
     ((string-prefix-p "#" room)
      (neoment-api-resolve-alias
       room
       (lambda (result)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error
              (format "Could not resolve %s: %s" room (neoment-http-error-message err)))
           (let ((room-id (car (plist-get result :ok)))
                 (servers (cdr (plist-get result :ok))))
             (if (neoment-has-room room-id)
                 (neoment-room--open-or-goto room-id event)
               (neoment-room-join-and-goto room event (or via servers))))))))
     (t (neoment-room-join-and-goto room event via)))))

(defun neoment-permalink-open (url)
  "Open URL in Neoment when it is a Matrix permalink.
A joined room goes to the linked message, or opens when the link names
none; a room the user is not in is offered to join first.  Return
non-nil when URL is a permalink, nil otherwise."
  (when-let* ((link (neoment-permalink-parse url)))
    (neoment-permalink--open link)
    t))

(defun neoment-permalink--uri-at-point ()
  "Return the `matrix:' URI at point, or nil."
  (save-excursion
    (let ((pos (point))
          (found nil))
      (goto-char (line-beginning-position))
      (while (and (not found)
                  (re-search-forward neoment-permalink--uri-regexp (line-end-position) t))
        (when (<= (match-beginning 0) pos (match-end 0))
          (setq found (match-string-no-properties 0))))
      found)))

(defun neoment-permalink--default ()
  "Return the link or URL at point, or nil."
  (or (let ((link (get-text-property (point) 'neoment-link)))
        (and (stringp link) link))
      (neoment-permalink--uri-at-point)
      (thing-at-point 'url t)))

;;;###autoload
(defun neoment-open-permalink (url)
  "Open the Matrix permalink URL in Neoment.
URL is a matrix.to link or a `matrix:' URI to a room or a message; it
is read in the minibuffer, defaulting to the link or URL at point.  A
joined room goes to the linked message, or opens when the link names
none; a room the user is not in is offered to join first, through the
servers the link names."
  (interactive
   (let ((default (neoment-permalink--default)))
     (list (and (neoment-logged-in-p)
                (read-string (format-prompt "Matrix link" default)
                             nil nil default)))))
  (cond
   ((not (neoment-logged-in-p)) (neoment-notify--error "Not logged in"))
   ((not (neoment-permalink-open url))
    (neoment-notify--error "Not a Matrix room or message link"))))

(provide 'neoment-permalink)
;;; neoment-permalink.el ends here
