;;; neoment-gap.el --- Fill the gaps of limited syncs  -*- lexical-binding: t; -*-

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

;; A limited sync leaves out events between the previous sync and its
;; own timeline.  For a room open in a buffer, that gap is recorded in
;; the room and its events are loaded with /messages, one request at a
;; time for the whole client.  A gap that is too long, or whose request
;; fails, stays recorded until the user asks for more of it; the room
;; buffers show a line at its place.
;;
;; There is no queue: `neoment-gap-fill' looks for the next gap in the
;; rooms, so a room that was left or closed needs no cleanup.

;;; Code:

(require 'cl-lib)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-notify)

(defconst neoment-gap-page-size 50
  "Number of events asked for in one gap request.")

(defconst neoment-gap-max-pages 5
  "Most pages of a gap loaded without a user action.")

(defconst neoment-gap-timeout 60
  "Seconds after which a gap request is abandoned.
Only one is in flight, so one that never ends would block the others.")

(defvar neoment-gap--in-flight nil
  "The gap request in flight, a list holding its gap, or nil.")

(defvar neoment-gap--count 0
  "Last place given in the line of gaps to load.")

(cl-defstruct (neoment-gap (:constructor neoment-gap--create)
                           (:copier nil))
  "Events between two syncs that are not loaded yet."
  from                                  ; token where the next page starts
  to                                    ; `since' token of the limited sync
  stop-id                               ; newest timeline event before the gap
  ts                                    ; of the oldest event loaded after the gap
  (state 'pending)                      ; `pending', `loading' or `stopped'
  (turn (cl-incf neoment-gap--count))   ; place in line, lowest is next
  (pages 0)                             ; loaded since the last user action
  manual)                               ; non-nil once the user asked for it

(defun neoment-gap--oldest (events ts)
  "Return the smallest timestamp of EVENTS and TS, or nil."
  (dolist (event events ts)
    (let ((event-ts (alist-get 'origin_server_ts event)))
      (when (and (numberp event-ts) (or (null ts) (< event-ts ts)))
        (setq ts event-ts)))))

(defun neoment-gap--objects (events)
  "Return the EVENTS that are JSON objects."
  (seq-filter #'consp events))

(defun neoment-gap--open-p (room)
  "Return non-nil when ROOM is a joined room open in a buffer."
  (and (neoment-room-is-tracked room)
       (eq (neoment-has-room (neoment-room-id room)) room)))

;;;; Recording

(defun neoment-gap-note-timeline (room timeline)
  "Record the gap before the sync TIMELINE of ROOM, if it has one.
Call it after the events of TIMELINE were applied and before the sync
token changes.  Return non-nil when a gap was recorded."
  (when (neoment-gap--open-p room)
    (let ((events (neoment-gap--objects (alist-get 'events timeline)))
          (from (alist-get 'prev_batch timeline))
          (since (neoment-client-sync-token neoment--client)))
      (prog1
          (when (and (eq (alist-get 'limited timeline) t) from since)
            (setf (neoment-room-gaps room)
                  (append (neoment-room-gaps room)
                          (list (neoment-gap--create
                                 :from from :to since
                                 :stop-id (neoment-room-timeline-end room)
                                 :ts (or (neoment-gap--oldest events nil)
                                         (neoment--now-ms)))))))
        (when events
          (setf (neoment-room-timeline-end room)
                (alist-get 'event_id (car (last events)))))))))

(defun neoment-gap-note-history (room chunk)
  "Note the history page CHUNK, newest event first, of ROOM.
The first page tells where the gaps recorded while it was loading end."
  (when-let* (((neoment-gap--open-p room))
              (newest (alist-get 'event_id (car (neoment-gap--objects chunk)))))
    (unless (neoment-room-timeline-end room)
      (setf (neoment-room-timeline-end room) newest))
    (dolist (gap (neoment-room-gaps room))
      (unless (neoment-gap-stop-id gap)
        (setf (neoment-gap-stop-id gap) newest)))))

;;;; Loading

(defun neoment-gap--wait (gap)
  "Put GAP at the end of the line of gaps to load."
  (setf (neoment-gap-state gap) 'pending
        (neoment-gap-turn gap) (cl-incf neoment-gap--count)))

(defun neoment-gap--next ()
  "Return (ROOM . GAP) for the next gap to load, or nil.
That is the pending gap that waits for longest.  A room without its
first history page has to wait for it."
  (let (best)
    (dolist (room (neoment-rooms))
      (when (and (neoment-room-is-tracked room) (neoment-room-prev-batch room))
        (dolist (gap (neoment-room-gaps room))
          (when (and (eq (neoment-gap-state gap) 'pending)
                     (or (null best)
                         (< (neoment-gap-turn gap) (neoment-gap-turn (cdr best)))))
            (setq best (cons room gap))))))
    best))

(defun neoment-gap-fill ()
  "Load a page of the next gap, unless a gap request is in flight."
  (unless neoment-gap--in-flight
    (pcase (neoment-gap--next)
      (`(,room . ,gap) (neoment-gap--request room gap)))))

(defun neoment-gap--request (room gap)
  "Request the next page of GAP of ROOM.
An error while sending counts as a failed request, so it does not reach
the caller.  When the user quits, GAP stops loading."
  (let* ((request (list gap))
         (sent nil)
         (callback (lambda (result)
                     ;; An answer to a request that was given up is late.
                     (when (eq neoment-gap--in-flight request)
                       (setq neoment-gap--in-flight nil)
                       (unwind-protect (neoment-gap--handle room gap result)
                         (neoment-gap-fill))))))
    (setq neoment-gap--in-flight request)
    (setf (neoment-gap-state gap) 'loading)
    (unwind-protect
        (progn
          (condition-case err
              (neoment-api-request
               'get (neoment-api-room-path (neoment-room-id room) "messages")
               :query `((limit . ,(number-to-string neoment-gap-page-size)) (dir . "b")
                        (from . ,(neoment-gap-from gap)) (to . ,(neoment-gap-to gap)))
               :timeout neoment-gap-timeout
               :callback callback)
            (error (funcall callback
                            (list :error (list :error (error-message-string err))))))
          (setq sent t))
      (when (and (not sent) (eq neoment-gap--in-flight request))
        (setq neoment-gap--in-flight nil)
        (setf (neoment-gap-state gap) 'stopped)
        (neoment-client-mark-room-changed (neoment-room-id room))))))

(defun neoment-gap--handle (room gap result)
  "Handle the RESULT of a request for GAP of ROOM.
Nothing happens when ROOM was left or closed, or GAP was dropped."
  (when (and (neoment-gap--open-p room) (memq gap (neoment-room-gaps room)))
    ;; Set first, so that an error below leaves the gap for the user.
    (setf (neoment-gap-state gap) 'stopped)
    (unwind-protect
        (if-let* ((err (plist-get result :error)))
            (when (neoment-gap-manual gap)
              (neoment-notify--error (concat "Error loading missing messages: "
                                             (neoment-http-error-message err))))
          (neoment-gap--apply-page room gap (plist-get result :ok)))
      (neoment-client-mark-room-changed (neoment-room-id room)))))

(defun neoment-gap--apply-page (room gap data)
  "Apply DATA, a page of GAP of ROOM, and note how far GAP is loaded."
  (let ((events (neoment-gap--objects (alist-get 'chunk data)))
        (end (alist-get 'end data))
        (stop-id (neoment-gap-stop-id gap)))
    (let ((neoment-events--segment 'live))
      (neoment-events-handle-history-page room data))
    (cl-incf (neoment-gap-pages gap))
    (setf (neoment-gap-ts gap) (neoment-gap--oldest events (neoment-gap-ts gap)))
    (cond
     ;; The last page was applied whole too: servers may order
     ;; /messages differently from sync.
     ((or (null end)
          (equal end (neoment-gap-from gap))
          (and stop-id
               (seq-some (lambda (event) (equal (alist-get 'event_id event) stop-id))
                         events)))
      (setf (neoment-room-gaps room) (remq gap (neoment-room-gaps room))))
     (t
      (setf (neoment-gap-from gap) end)
      (when (< (neoment-gap-pages gap) neoment-gap-max-pages)
        (neoment-gap--wait gap))))
    ;; After the gap moved its line, which joining may move again.
    (neoment-room--note-page room (neoment-events-timeline-ids events) 'live)))

(defun neoment-gap-load-more (room gap)
  "Load more of GAP of ROOM, at the user's request."
  (if (not (eq (neoment-gap-state gap) 'stopped))
      (neoment-notify--message "Already loading")
    (setf (neoment-gap-pages gap) 0
          (neoment-gap-manual gap) t)
    (neoment-gap--wait gap)
    (neoment-gap-fill)
    (neoment-client-mark-room-changed (neoment-room-id room))))

;;;; Detached windows

;; The room buffer can show a detached window of the timeline instead
;; of the live timeline (see the `detached' slot of `neoment-room').
;; Both runs are told apart by event id: the window knows its ids, and
;; every other event the room holds is live.  The pages of both runs
;; are reported here, so that the window joins the live timeline as
;; soon as the two share an event.

(defun neoment-room--relation-target (event)
  "Return the id of the event EVENT applies to, or nil.
That is the target of a reaction, of an edit, of a redaction, or of a
poll response or end (an `m.reference' to the poll), which may be
encrypted."
  (let* ((content (alist-get 'content event))
         (relates (and (consp content) (alist-get 'm.relates_to content)))
         (rel-type (and (consp relates) (alist-get 'rel_type relates))))
    (cond
     ((equal (alist-get 'type event) "m.room.redaction")
      (or (alist-get 'redacts event)
          (and (consp content) (alist-get 'redacts content))))
     ((or (member rel-type '("m.annotation" "m.replace"))
          (and (equal rel-type "m.reference")
               (member (alist-get 'type event)
                       (append '("m.room.encrypted")
                               neoment-events-poll-response-types
                               neoment-events-poll-end-types))))
      (alist-get 'event_id relates)))))

(defun neoment-room--thread-only-p (room id)
  "Return non-nil when ROOM holds the event ID only for a thread.
That is a message loaded only for a thread, or a reaction, edit or
redaction of one, or of such an event.  Dropping a window keeps the
window's own reactions, edits and redactions of a message of an open
thread (see `neoment-room--drop-window'), yet the live timeline never
held them."
  (let ((hops 0) (result nil))
    (while (and id (not result) (< hops 4))
      (if-let* ((message (neoment-room-get-message room id)))
          (setq result (neoment-message-thread-only message)
                id nil)
        (setq id (neoment-room--relation-target
                  (gethash id (neoment-room-events room)))
              hops (1+ hops))))
    result))

(defun neoment-room--live-ids (room segment ids)
  "Return the IDS of a page of the window SEGMENT that ROOM holds live.
Call it before the page is applied.  An id is live when ROOM handled
it, it is not one of SEGMENT, and ROOM does not hold it only for a
thread (see `neoment-room--thread-only-p'): applying the page would
make such a message room history, but the live timeline never held it."
  (let ((window (neoment-segment-ids segment)))
    (seq-filter (lambda (id)
                  (and (not (gethash id window))
                       (gethash id (neoment-room-events room))
                       (not (neoment-room--thread-only-p room id))))
                ids)))

(defun neoment-room--window-oldest-ts (room segment)
  "Return the smallest timestamp of the events of SEGMENT in ROOM, or nil."
  (let ((oldest nil))
    (maphash (lambda (id _)
               (let ((ts (alist-get 'origin_server_ts
                                    (gethash id (neoment-room-events room)))))
                 (when (and (numberp ts) (or (null oldest) (< ts oldest)))
                   (setq oldest ts))))
             (neoment-segment-ids segment))
    oldest))

(defun neoment-room--join-live (room segment)
  "Make the window SEGMENT of ROOM part of its live timeline.
A gap that starts before the window and whose line is below the
window's oldest event moves its line above that event, so it stays
above the messages that are live from now on.  The room buffer shows
the live timeline again when SEGMENT is the window it shows."
  (when-let* ((oldest (neoment-room--window-oldest-ts room segment)))
    (dolist (gap (neoment-room-gaps room))
      (let ((stop-ts (and (neoment-gap-stop-id gap)
                          (neoment-room-event-timestamp room (neoment-gap-stop-id gap)))))
        (when (and (numberp stop-ts) (< stop-ts oldest)
                   (> (neoment-gap-ts gap) oldest))
          (setf (neoment-gap-ts gap) oldest)))))
  (when (eq (neoment-room-detached room) segment)
    (setf (neoment-room-detached room) nil)))

(defun neoment-room--note-page (room ids source &optional live reached-end)
  "Note that a page holding the timeline event IDS was applied to ROOM.
SOURCE is `live' for a sync timeline, a missing messages page or a live
history page: the window of ROOM, if any, joins the live timeline when
it holds one of IDS.  Otherwise SOURCE is the `neoment-segment' the page
belongs to: IDS are added to it, and it joins the live timeline when
LIVE, what `neoment-room--live-ids' returned before the page was
applied, is non-nil, or when REACHED-END is non-nil, for a newer page
that reached the live end.  Return non-nil when a window joined."
  (if (eq source 'live)
      (when-let* ((segment (neoment-room-detached room))
                  ((seq-some (lambda (id) (gethash id (neoment-segment-ids segment)))
                             ids)))
        (neoment-room--join-live room segment)
        t)
    (dolist (id ids)
      (puthash id t (neoment-segment-ids source)))
    (when (or live reached-end)
      (neoment-room--join-live room source)
      t)))

(defun neoment-gap--forget-request ()
  "Forget the gap request in flight, whose callback will not run."
  (setq neoment-gap--in-flight nil))

(add-hook 'neoment-client-reset-hook #'neoment-gap--forget-request)
(add-hook 'neoment-http-shutdown-hook #'neoment-gap--forget-request)

(provide 'neoment-gap)
;;; neoment-gap.el ends here
