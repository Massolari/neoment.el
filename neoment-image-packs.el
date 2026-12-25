;;; neoment-image-packs.el --- MSC2545 image packs  -*- lexical-binding: t; -*-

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

;; Image packs (MSC2545) as offered by Cinny, FluffyChat and Nheko: the
;; user's own pack (`im.ponies.user_emotes'), the room packs enabled
;; everywhere (`im.ponies.emote_rooms') and each room's packs
;; (`im.ponies.room_emotes' state events).  Sync and the cache keep the
;; raw data, see `neoment-client'; this file turns it into sticker
;; candidates and fetches the packs of rooms whose packs are unknown.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)

(defconst neoment-image-packs-user-pack-name "Your pack"
  "Name of the user's own pack when it has no display name.")

;;;; Parsing

(defun neoment-image-packs--usage (value)
  "Return VALUE when it is a non-empty list of usages, else nil.
A JSON object decodes to an alist, which is not a list of usages."
  (and (consp value) (proper-list-p value) (seq-every-p #'stringp value) value))

(defun neoment-image-packs--sticker-p (image pack)
  "Return non-nil when the effective usage of IMAGE includes `sticker'.
IMAGE is a parsed image object and PACK the parsed `pack' object of its
pack.  The effective usage is the image's `usage' when it is a
non-empty list, else the pack's, else both `sticker' and `emoticon'."
  (let ((usage (or (neoment-image-packs--usage (alist-get 'usage image))
                   (neoment-image-packs--usage
                    (and (listp pack) (alist-get 'usage pack))))))
    (or (null usage) (member "sticker" usage))))

(defun neoment-image-packs--pack-name (content fallback)
  "Return the name of the pack CONTENT, or FALLBACK.
The name is `pack.display_name' when it is a non-empty string."
  (or (neoment-events--non-empty-string
       (neoment-json-get content 'pack 'display_name))
      fallback))

(defun neoment-image-packs--stickers-of (content fallback)
  "Return the sticker images of the pack CONTENT, in order.
Each is a plist (:shortcode :url :body :info :pack-name); the pack name
falls back to FALLBACK.  Images whose `url' is not an mxc URI, that are
not objects, or whose shortcode is blank once control characters are
spaces, are skipped; an `images' that is not an object gives
none."
  (let* ((images (neoment-client--json-object
                  (and (listp content) (alist-get 'images content))))
         (pack (and (listp content) (alist-get 'pack content)))
         (name (neoment-image-packs--pack-name content fallback))
         (result nil))
    (dolist (pair images)
      (let ((image (cdr pair)))
        ;; A blank shortcode gives a blank label, which an empty answer
        ;; to the prompt would choose.
        (when (and (not (string-blank-p (neoment-image-packs--clean
                                         (symbol-name (car pair)))))
                   (neoment-client--json-object image)
                   (neoment-events-mxc-p (alist-get 'url image))
                   (neoment-image-packs--sticker-p image pack))
          (push (list :shortcode (symbol-name (car pair))
                      :url (alist-get 'url image)
                      :body (alist-get 'body image)
                      :info (alist-get 'info image)
                      :pack-name name)
                result))))
    (nreverse result)))

(defun neoment-image-packs--room-pack-fallback (room key)
  "Return the name of the pack KEY of ROOM when it has no display name."
  (if (string-empty-p key)
      (neoment-room-display-name (neoment-room-id room))
    key))

(defun neoment-image-packs--room-packs (room)
  "Return the known packs of ROOM, nil when none or unknown."
  (let ((packs (and room (neoment-room-image-packs room))))
    (and (listp packs) packs)))

(defun neoment-image-packs--enabled (room-id)
  "Return the enabled packs as (ROOM-ID . STATE-KEY), in order.
They are the `rooms' of `im.ponies.emote_rooms'.  ROOM-ID is the room
whose packs come first, so it is not listed."
  (let ((rooms (neoment-client--json-object
                (alist-get 'rooms (neoment-client-image-pack-data
                                   "im.ponies.emote_rooms"))))
        (result nil))
    (dolist (pair rooms)
      (let ((id (symbol-name (car pair))))
        (unless (equal id room-id)
          (dolist (key (neoment-client--json-object (cdr pair)))
            (push (cons id (symbol-name (car key))) result)))))
    (nreverse result)))

(defun neoment-image-packs-rooms-to-fetch (room-id)
  "Return the ids of the rooms whose packs must be fetched for ROOM-ID.
They are ROOM-ID and the joined and loaded rooms of the enabled packs,
whose packs are unknown."
  (seq-filter (lambda (id)
                (let ((room (neoment-has-room id)))
                  (and room (not (neoment-room-image-packs-known-p room)))))
              (delete-dups (cons room-id (mapcar #'car (neoment-image-packs--enabled
                                                        room-id))))))

;;;; Candidates

(defun neoment-image-packs--clean (text)
  "Return TEXT with newlines and other control characters as spaces."
  (replace-regexp-in-string "[[:cntrl:]\177\u0085\u2028\u2029]" " " text t t))

(defun neoment-image-packs--label (stickers)
  "Return the candidates (LABEL . PLIST) of the sticker plists STICKERS.
The label is the shortcode, or `shortcode (pack name)' when another
sticker has the same shortcode, with ` <N>' added while still not
unique."
  (let ((counts (make-hash-table :test 'equal))
        (seen (make-hash-table :test 'equal)))
    (dolist (sticker stickers)
      (cl-incf (gethash (plist-get sticker :shortcode) counts 0)))
    (mapcar (lambda (sticker)
              (let* ((shortcode (plist-get sticker :shortcode))
                     (base (neoment-image-packs--clean
                            (if (> (gethash shortcode counts) 1)
                                (format "%s (%s)" shortcode
                                        (plist-get sticker :pack-name))
                              shortcode)))
                     (label base)
                     (n 1))
                (while (gethash label seen)
                  (setq n (1+ n)
                        label (format "%s <%d>" base n)))
                (puthash label t seen)
                (cons label sticker)))
            stickers)))

(defun neoment-image-packs-stickers (room-id)
  "Return the sticker candidates of the room ROOM-ID as (LABEL . PLIST).
PLIST has :url, :body, :info, :shortcode and :pack-name.  They come
from the user's pack, then the packs of ROOM-ID, then the enabled packs
of joined and loaded rooms, each pack once.  Unknown sources give
nothing, and nothing is requested."
  (let ((stickers nil)
        (seen (make-hash-table :test 'equal))
        (room (neoment-has-room room-id)))
    (setq stickers
          (append stickers
                  (neoment-image-packs--stickers-of
                   (neoment-client-image-pack-data "im.ponies.user_emotes")
                   neoment-image-packs-user-pack-name)))
    (dolist (pair (neoment-image-packs--room-packs room))
      (puthash (cons room-id (car pair)) t seen)
      (setq stickers
            (append stickers
                    (neoment-image-packs--stickers-of
                     (plist-get (cdr pair) :content)
                     (neoment-image-packs--room-pack-fallback room (car pair))))))
    (dolist (enabled (neoment-image-packs--enabled room-id))
      (let* ((other (neoment-has-room (car enabled)))
             (pack (assoc (cdr enabled) (neoment-image-packs--room-packs other))))
        (when (and pack (not (gethash enabled seen)))
          (puthash enabled t seen)
          (setq stickers
                (append stickers
                        (neoment-image-packs--stickers-of
                         (plist-get (cdr pack) :content)
                         (neoment-image-packs--room-pack-fallback
                          other (cdr enabled))))))))
    (neoment-image-packs--label stickers)))

(defun neoment-image-packs-annotation-function (candidates)
  "Return an annotation function showing the pack name of CANDIDATES.
CANDIDATES is the list returned by `neoment-image-packs-stickers'."
  (lambda (label)
    (when-let* ((sticker (cdr (assoc label candidates))))
      (concat "  " (propertize (neoment-image-packs--clean
                                (plist-get sticker :pack-name))
                               'face 'completions-annotations)))))

(defun neoment-image-packs-completion-table (candidates)
  "Return a completion table of the sticker CANDIDATES.
Its metadata shows the pack name of each and has the category
`neoment-sticker'."
  (let ((annotate (neoment-image-packs-annotation-function candidates)))
    (lambda (string predicate action)
      (if (eq action 'metadata)
          `(metadata (category . neoment-sticker)
                     (annotation-function . ,annotate)
                     (display-sort-function . identity))
        (complete-with-action action candidates string predicate)))))

;;;; Fetching unknown room packs

(defun neoment-image-packs--apply-state (room events &optional later)
  "Make the packs of ROOM those of the room state EVENTS.
LATER are the live pack changes kept while EVENTS were fetched, see
`neoment-events-room-pack-fetch-end'; they are newer than EVENTS, so
they are applied on top.  Nothing changes when the packs became known
meanwhile."
  (unless (neoment-room-image-packs-known-p room)
    (setf (neoment-room-image-packs room) nil)
    (dolist (event (and (proper-list-p events) events))
      (when (and (consp event)
                 (equal (alist-get 'type event) "im.ponies.room_emotes"))
        (neoment-events--set-room-pack room event nil t)))
    (mapc #'funcall later)))

(defun neoment-image-packs-ensure-rooms (room-ids callback)
  "Fetch the packs of the rooms ROOM-IDS that are unknown, then call CALLBACK.
Each room is fetched with `GET /rooms/<r>/state', all at once; a failed
room stays unknown.  Live pack events of a room that arrive while its
fetch is in flight are applied on top of the fetched state.  CALLBACK
is called once with no argument, when every request answered, or at
once when no pack is unknown."
  (let* ((rooms (seq-filter (lambda (room)
                              (and room (not (neoment-room-image-packs-known-p room))))
                            (mapcar #'neoment-has-room (delete-dups
                                                        (copy-sequence room-ids)))))
         (left (length rooms)))
    (if (zerop left)
        (funcall callback)
      (dolist (room rooms)
        (neoment-events-room-pack-fetch-start room)
        (condition-case nil
            (neoment-api-request
             'get (neoment-api-room-path (neoment-room-id room) "state")
             :callback
             (lambda (result)
               (let ((later (neoment-events-room-pack-fetch-end room)))
                 (unless (plist-get result :error)
                   (ignore-errors
                     (neoment-image-packs--apply-state
                      room (plist-get result :ok) later))))
               (when (zerop (setq left (1- left)))
                 (funcall callback))))
          (error (neoment-events-room-pack-fetch-end room)
                 (when (zerop (setq left (1- left)))
                   (funcall callback))))))))

(provide 'neoment-image-packs)
;;; neoment-image-packs.el ends here
