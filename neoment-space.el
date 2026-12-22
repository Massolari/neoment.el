;;; neoment-space.el --- Space buffers  -*- lexical-binding: t; -*-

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

;; A buffer showing the hierarchy of a space (from /hierarchy), from
;; which rooms can be joined and opened.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'text-property-search)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-media)
(require 'neoment-notify)
(require 'neoment-rooms)
(require 'neoment-room)
(require 'neoment-preview)
(require 'neoment-create)

(defvar-local neoment-space--id nil
  "Id of the space shown in the current buffer.")

(defvar-local neoment-space--hierarchy nil
  "The rooms of the last fetched hierarchy.")

(defvar-local neoment-space--load 0
  "Number of the latest hierarchy load of the buffer.
A load whose number differs from it was superseded and is dropped.")

(defvar-local neoment-space--avatar nil
  "Avatar URL of the space chosen by the latest render, or nil.")

(defvar-local neoment-space--avatar-file nil
  "Local file of the avatar image last shown in the buffer.")

(defvar-local neoment-space--avatar-zoomed nil
  "Non-nil when the avatar is shown at window size.")

(defvar neoment-space--created nil
  "The spaces created in this session, as (USER-ID . SPACE-ID) pairs.
Their creator is a member of them, even before sync delivers them.")

;;;; Rendering

(defun neoment-space--room-line (room level &optional content)
  "Return the line of the hierarchy ROOM at indentation LEVEL.
CONTENT is the `children_state' content that placed ROOM in the tree,
nil for the root; a `suggested' child gets a Suggested bubble.  A
world-readable room, not a space, that the user has not joined gets a
Preview bubble, except on the root line."
  (let* ((id (alist-get 'room_id room))
         (is-space (equal (alist-get 'room_type room) "m.space"))
         (icon (neoment-icon (if is-space 'space 'room)))
         (name (let ((n (alist-get 'name room)))
                 (cond ((and (stringp n) (not (string-empty-p n))) n)
                       ((neoment-has-room id) (neoment-room-display-name id))
                       (t "(No Name)"))))
         (topic (alist-get 'topic room))
         (head (concat (make-string (* 2 level) ?\s) icon "  "))
         (title (format "%s (%d members)" name (or (alist-get 'num_joined_members room) 0)))
         (topic-text (if (and (stringp topic) (not (string-empty-p topic)))
                         (propertize (concat " - " (replace-regexp-in-string "\n\\(?:.\\|\n\\)*" "..." topic))
                                     'face 'neoment-comment)
                       ""))
         rest joined suggested preview)
    (when is-space
      (setq head (propertize head 'face 'neoment-section-title)
            title (propertize title 'face 'neoment-section-title)))
    ;; Each bubble is measured with the rest of its line, which can hold
    ;; glyphs taller than the default font, so its caps span the line.
    (setq rest (concat head title topic-text)
          joined (and (neoment-room-is-member-p id)
                      (concat (neoment-faces-measured-bubble "Joined" nil rest) " "))
          suggested (and (consp content) (eq (alist-get 'suggested content) t)
                         (concat (neoment-faces-measured-bubble "Suggested" nil rest) " "))
          preview (and (> level 0) (not is-space) (not joined)
                       (eq (alist-get 'world_readable room) t)
                       (concat (neoment-faces-measured-bubble "Preview" nil rest) " ")))
    (concat head (or joined "") (or suggested "") (or preview "") title topic-text)))

(defun neoment-space--string (value)
  "Return VALUE when it is a non-empty string, else nil."
  (and (stringp value) (not (string-empty-p value)) value))

(defun neoment-space--tree (space-id rooms)
  "Return the tree lines of SPACE-ID from the hierarchy ROOMS.
Each line carries the `neoment-space-item' property, a plist
\(:room-id :via :is-space :parent :content :world-readable :join-rule
:alias).  `:parent' is the space whose `children_state' placed the line
and `:content' the content of that entry; both are nil for the root.
`:world-readable' is t, `:false' or nil (unknown), and `:join-rule' and
`:alias' are the entry's join rule and canonical alias, or nil."
  (let ((seen (make-hash-table :test 'equal))
        (by-id (make-hash-table :test 'equal))
        (lines nil))
    ;; The first entry of a room wins, as a linear search would find.
    (dolist (room rooms)
      (let ((id (alist-get 'room_id room)))
        (unless (gethash id by-id)
          (puthash id room by-id))))
    (cl-labels
        ((find (id) (gethash id by-id))
         (add (room level via parent content)
           (let ((id (alist-get 'room_id room)))
             (unless (gethash id seen)
               (puthash id t seen)
               (push (propertize (neoment-space--room-line room level content)
                                 'neoment-space-item
                                 (list :room-id id :via via
                                       :is-space (equal (alist-get 'room_type room) "m.space")
                                       :parent parent :content content
                                       :world-readable (alist-get 'world_readable room)
                                       :join-rule (neoment-space--string
                                                   (alist-get 'join_rule room))
                                       :alias (neoment-space--string
                                               (alist-get 'canonical_alias room))))
                     lines)
               (dolist (child (alist-get 'children_state room))
                 (let ((child-room (find (alist-get 'state_key child))))
                   (when child-room
                     (add child-room (1+ level)
                          (neoment-json-get child 'content 'via)
                          id (alist-get 'content child)))))))))
      (let ((root (or (find space-id) (car rooms))))
        (when root (add root 0 nil nil nil))))
    (nreverse lines)))

(defun neoment-space--entry (room-id rooms)
  "Return the entry of the hierarchy ROOMS whose `room_id' is ROOM-ID.
Return nil when there is none; no other entry is used."
  (seq-find (lambda (r) (equal (alist-get 'room_id r) room-id)) rooms))

(defun neoment-space--display-name (room-id rooms)
  "Return the name of ROOM-ID given the hierarchy ROOMS.
A joined or invited room has its local display name.  Otherwise the
non-empty `name', else the non-empty `canonical_alias', of the entry of
ROOMS whose `room_id' is ROOM-ID is used, else ROOM-ID.  No other
entry is used, so another room's name never labels ROOM-ID."
  (if (neoment--any-room room-id)
      (neoment-room-display-name room-id)
    (let ((entry (neoment-space--entry room-id rooms)))
      (or (seq-find (lambda (v) (and (stringp v) (not (string-empty-p v))))
                    (list (alist-get 'name entry) (alist-get 'canonical_alias entry)))
          room-id))))

(defun neoment-space-render (space-id rooms)
  "Return the text of the space buffer of SPACE-ID with hierarchy ROOMS.
The topic is the local one of a joined space, else the `topic' of the
entry of ROOMS whose `room_id' is SPACE-ID."
  (let* ((space (neoment-has-room space-id))
         (topic (if space
                    (neoment-room-topic space)
                  (alist-get 'topic (neoment-space--entry space-id rooms))))
         (topic-lines (and (stringp topic)
                           (seq-filter (lambda (l) (string-match-p "[^[:space:]]" l))
                                       (split-string topic "\n"))))
         (tree (neoment-space--tree space-id rooms)))
    (concat
     (propertize (neoment-space--display-name space-id rooms) 'face 'neoment-rooms-title) "\n"
     "\n"
     (propertize "Topic:" 'face 'bold) "\n"
     (if topic-lines (mapconcat #'identity topic-lines "\n") "No topic") "\n"
     "\n"
     (propertize "Rooms:" 'face 'bold) "\n"
     (if (cdr tree)
         (mapconcat #'identity tree "\n")
       (concat (or (car tree) "") (if tree "\n" "") "  No rooms in this space")))))

;;;; Avatar

(defun neoment-space--avatar-url (space-id rooms)
  "Return the avatar URL of SPACE-ID from the hierarchy ROOMS, or nil.
The first `mxc://' URL among the root entry's `avatar_url' and the
avatar of the locally known space room is used, so a root URL that is
not `mxc://' does not hide a valid local one."
  (let* ((root (or (neoment-space--entry space-id rooms) (car rooms)))
         (space (neoment-has-room space-id)))
    (seq-find #'neoment-events-mxc-p
              (list (alist-get 'avatar_url root)
                    (and space (neoment-room-avatar-url space))))))

(defun neoment-space--avatar-pos ()
  "Return the position of the avatar shown in the buffer, or nil.
The avatar line is two characters, an image-displaying space and a
newline; only the first one carries the `neoment-space-avatar'
property, so the result is the start of the avatar line."
  (text-property-any (point-min) (point-max) 'neoment-space-avatar t))

(defun neoment-space--avatar-image (file zoomed)
  "Return the image of FILE at the 16x8 size, or the zoomed size if ZOOMED.
The zoomed size comes from `neoment-media-avatar-size': the window body
width, and its height minus three lines, of the window chosen by
`neoment-media--image-window'.  It is used only when the buffer is
shown in a window.
Return nil when FILE cannot be made into an image."
  (let ((size (neoment-media-avatar-size (neoment-media--image-window (current-buffer))
                                         zoomed)))
    (ignore-errors
      (create-image file nil nil :max-width (car size) :max-height (cdr size)))))

(defun neoment-space--show-avatar (mxc file)
  "Show the avatar FILE of MXC on the line after the space name.
Do nothing when MXC is no longer the avatar of the buffer, when an
avatar is already shown, or when FILE cannot be made into an image."
  (when (and (equal mxc neoment-space--avatar)
             (not (neoment-space--avatar-pos)))
    (let ((image (neoment-space--avatar-image file neoment-space--avatar-zoomed)))
      (when image
        (setq neoment-space--avatar-file file)
        (let ((inhibit-read-only t))
          (save-excursion
            (goto-char (point-min))
            (forward-line 1)
            ;; Before markers, so a point at the start of the line
            ;; stays on the line it was on.
            (insert-before-markers
             (propertize " " 'display image 'neoment-space-avatar t) "\n")))))))

(defun neoment-space--fetch-avatar (buffer)
  "Download the avatar of the space in BUFFER and show it.
Only `mxc://' avatars are downloaded, and only when BUFFER is shown in
a window of a graphical frame, on any frame."
  (let ((mxc (buffer-local-value 'neoment-space--avatar buffer))
        (window (neoment-media--image-window buffer)))
    (when (and window (display-graphic-p (window-frame window))
               (neoment-events-mxc-p mxc))
      (neoment-media-image-file
       mxc (lambda (result)
             (when (and (plist-get result :ok) (buffer-live-p buffer))
               (with-current-buffer buffer
                 (neoment-space--show-avatar mxc (plist-get result :ok)))))))))

(defun neoment-space--window-shown (window)
  "Fetch the avatar of the space buffer that WINDOW now shows.
The hierarchy may have been rendered while the buffer was not shown,
so its avatar was not downloaded.  Do nothing when the buffer is not
in `neoment-space-mode' or the avatar is already shown."
  (let ((buffer (window-buffer window)))
    (with-current-buffer buffer
      (when (and (derived-mode-p 'neoment-space-mode)
                 (not (neoment-space--avatar-pos)))
        (neoment-space--fetch-avatar buffer)))))

;;;; Buffer

(defvar-keymap neoment-space-create-map
  :doc "Keymap of the creation commands of `neoment-space-mode'."
  "r" #'neoment-space-create-room
  "s" #'neoment-space-create-subspace)

(defvar-keymap neoment-space-mode-map
  :doc "Keymap of `neoment-space-mode'."
  :parent special-mode-map
  "RET" #'neoment-space-enter
  "p" #'neoment-space-preview
  "a" #'neoment-space-add-room
  "c" neoment-space-create-map
  "d" #'neoment-space-remove-room
  "s" #'neoment-space-toggle-suggested
  "C" #'neoment-space-create-subspace
  "q" #'neoment-space-quit
  "g" #'revert-buffer
  "o" #'neoment-space-open-avatar
  "z" #'neoment-space-toggle-avatar-zoom
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "l" #'neoment-toggle-rooms-list
  "?" #'describe-mode)

(define-derived-mode neoment-space-mode special-mode "Neoment Space"
  "Major mode for Neoment space buffers.

\\{neoment-space-mode-map}"
  (setq-local buffer-undo-list t
              revert-buffer-function (lambda (&rest _) (neoment-space-reload)))
  (add-hook 'window-buffer-change-functions #'neoment-space--window-shown nil t)
  (add-hook 'text-scale-mode-hook #'neoment-space--text-scaled nil t)
  (hl-line-mode 1))

(defun neoment-space--text-scaled ()
  "Follow a `text-scale-mode' change of the current space buffer.
When a graphic window shows it, schedule a re-render from the cached
hierarchy, so the bubbles' cap images are measured at the new size;
repeated scale steps cause one render."
  (let ((window (neoment-faces-measure-window)))
    (when (and window (display-graphic-p (window-frame window)))
      (neoment-ui-schedule (current-buffer) #'neoment-space--render-in-window))))

(defun neoment-space--insert (text)
  "Replace the buffer text with TEXT, keeping point on the same item.
Point goes to the line of TEXT showing the room and parent of the
item at point.  When point is not on an item, or TEXT does not show
it, point goes to the same line number; an avatar line above the
line of point is not counted, since TEXT has none."
  (let* ((avatar-pos (neoment-space--avatar-pos))
         (line (- (line-number-at-pos)
                  (if (and avatar-pos (< avatar-pos (line-beginning-position))) 1 0)))
         (item (get-text-property (line-beginning-position) 'neoment-space-item)))
    (neoment-ui-replace-text
     text 'neoment-space-item
     (lambda (value) (list (plist-get value :room-id) (plist-get value :parent)))
     (and item (list (plist-get item :room-id) (plist-get item :parent)))
     line)))

(defun neoment-space--render-buffer ()
  "Render the current space buffer again from its cached hierarchy.
No request is sent.  Point stays on its item, as `neoment-space--insert'
keeps it, and the avatar is shown again.  The bubbles are measured in
the window that shows the buffer, in any frame; when none does, the
buffer is rendered again once a window shows it.  Do nothing while the
hierarchy has not been loaded."
  (when neoment-space--hierarchy
    (let ((neoment--bubble-edges (neoment-faces-buffer-bubble-edges)))
      (neoment-space--insert
       (neoment-space-render neoment-space--id neoment-space--hierarchy)))
    (neoment-space--fetch-avatar (current-buffer))
    (unless (neoment-faces-measure-window)
      (neoment-ui-schedule (current-buffer) #'neoment-space--render-in-window))))

(defun neoment-space--start-line (pos)
  "Return the line of POS, not counting an avatar line above it.
The avatar line counts only when it is before the line of POS, so a
POS on the avatar line itself gives the avatar line."
  (let ((avatar-pos (neoment-space--avatar-pos))
        (start (save-excursion (goto-char pos) (line-beginning-position))))
    (- (line-number-at-pos pos)
       (if (and avatar-pos (< avatar-pos start)) 1 0))))

(defun neoment-space--start-line-pos (line)
  "Return the start of LINE, as `neoment-space--start-line' counts it.
LINE is clamped to the last line of the buffer."
  (save-excursion
    (goto-char (point-min))
    (forward-line (1- line))
    (let ((avatar-pos (neoment-space--avatar-pos)))
      (when (and avatar-pos (< avatar-pos (point)))
        (forward-line 1)))
    (line-beginning-position)))

(defun neoment-space--render-in-window ()
  "Render the current space buffer again in its window.
Rendering in the window keeps its window point on the item, and the
window start stays on the same line; the avatar line, removed and
shown again by the render, is not counted.  When no window shows the
buffer, render it plainly."
  (if-let* ((window (neoment-faces-measure-window)))
      (with-selected-window window
        (let ((start-line (neoment-space--start-line (window-start window))))
          (neoment-space--render-buffer)
          (set-window-start window (neoment-space--start-line-pos start-line) t)))
    (neoment-space--render-buffer)))

(defun neoment-space--fetch-page (buffer space-id load from rooms sent)
  "Fetch the hierarchy page of SPACE-ID starting at the token FROM.
FROM is nil for the first page.  ROOMS are the rooms of the previous
pages and SENT the tokens already sent in this load.  The next page
is requested while the response has a non-empty `next_batch' not in
SENT and lists some `rooms'; after the last page, all the rooms are
rendered in BUFFER.  Nothing is done when LOAD is no longer the latest
load of BUFFER, or BUFFER was killed."
  (neoment-api-request
   'get (format "/_matrix/client/v1/rooms/%s/hierarchy" (neoment-api-encode space-id))
   :query (and from (list (cons 'from from)))
   :callback
   (lambda (result)
     (when (neoment-ui-load-current-p buffer 'neoment-space--load load)
       (if (plist-get result :error)
           (neoment-notify--error
            (concat "Failed to fetch space hierarchy: "
                    (neoment-http-error-message (plist-get result :error))))
         (let* ((response (plist-get result :ok))
                (page (alist-get 'rooms response))
                (rooms (append rooms page))
                (next (alist-get 'next_batch response))
                (sent (if from (cons from sent) sent)))
           ;; A repeated token (a cycle) or an empty page ends the
           ;; paging, so a misbehaving server cannot loop forever.
           (if (and (stringp next) (not (string-empty-p next))
                    page (not (member next sent)))
               (neoment-space--fetch-page buffer space-id load next rooms sent)
             (with-current-buffer buffer
               (setq neoment-space--hierarchy rooms)
               (let ((neoment--bubble-edges (neoment-faces-buffer-bubble-edges)))
                 (neoment-space--insert
                  (neoment-space-render space-id neoment-space--hierarchy)))
               (rename-buffer (neoment-space-buffer-name space-id neoment-space--hierarchy) t)
               (setq neoment-space--avatar
                     (neoment-space--avatar-url space-id neoment-space--hierarchy))
               (neoment-space--fetch-avatar buffer)
               ;; Rendered while hidden: the bubbles were not measured
               ;; in a window, so render again once one shows it.
               (unless (neoment-faces-measure-window)
                 (neoment-ui-schedule buffer #'neoment-space--render-in-window))))))))))

(defun neoment-space--ensure-buffer ()
  "Signal a user error unless the current buffer shows a space."
  (unless neoment-space--id
    (user-error "Not in a space buffer")))

(defun neoment-space-reload ()
  "Fetch the hierarchy of the current space again and render it.
Every page of the hierarchy is fetched before the tree is rendered; a
newer reload drops the pages of an older one.  The power levels and
creators of a joined space are fetched too, when they are unknown, for
the permission of managing its rooms."
  (interactive)
  (neoment-space--ensure-buffer)
  (let ((buffer (current-buffer))
        (space-id neoment-space--id)
        (load (cl-incf neoment-space--load)))
    (when (neoment-has-room space-id)
      (neoment-room--fetch-power-levels space-id))
    (neoment-space--fetch-page buffer space-id load nil nil nil)))

(defun neoment-space-buffer-name (space-id &optional rooms)
  "Return the buffer name of SPACE-ID given the hierarchy ROOMS.
The name is from `neoment-space--display-name'."
  (format "*neoment-space: %s*" (neoment-space--display-name space-id rooms)))

(defun neoment-space-open (space-id)
  "Show the hierarchy of SPACE-ID."
  (let ((buffer (seq-find (lambda (b)
                            (and (eq (buffer-local-value 'major-mode b) 'neoment-space-mode)
                                 (equal (buffer-local-value 'neoment-space--id b) space-id)))
                          (buffer-list))))
    (unless buffer
      (setq buffer (generate-new-buffer (neoment-space-buffer-name space-id)))
      (with-current-buffer buffer
        (neoment-space-mode)
        (setq neoment-space--id space-id)
        (let ((inhibit-read-only t)) (insert "Loading space..."))))
    (switch-to-buffer buffer)
    (neoment-space-reload)
    buffer))

(defun neoment-space-enter ()
  "Open, or offer to join, the room or space on the current line."
  (interactive)
  (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
    (if (null item)
        (neoment-notify--error "No room or space under the cursor")
      (neoment-rooms-join-or-open (plist-get item :room-id) (plist-get item :via)
                                  (plist-get item :is-space) nil nil
                                  (plist-get item :alias)))))

(defun neoment-space-preview ()
  "Preview the room on the current line without joining it.
A room the user joined opens, and a space opens in its space buffer.
A room that is not world readable cannot be previewed: the user is
offered to join or knock instead."
  (interactive)
  (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
    (if (null item)
        (neoment-notify--error "No room or space under the cursor")
      (let ((id (plist-get item :room-id))
            (via (plist-get item :via))
            (rule (plist-get item :join-rule))
            (alias (plist-get item :alias)))
        (cond
         ((neoment-room-is-member-p id)
          (neoment-rooms-open-room id (plist-get item :is-space)))
         ((plist-get item :is-space)
          (neoment-rooms-open-room id t))
         ((eq (plist-get item :world-readable) :false)
          (neoment-preview-offer-join id via rule alias))
         (t (neoment-preview-room id via rule alias)))))))

;;;; Managing rooms

(defconst neoment-space--no-permission
  "You do not have permission to manage rooms in this space"
  "Message shown when the user may not manage the rooms of a space.")

(defun neoment-space--may-manage-p (space-id)
  "Return non-nil when the user may manage the children of SPACE-ID.
A space that is not known locally has unknown power levels, so the
user may, and the server decides."
  (neoment-room-can-send-state-p (neoment-has-room space-id) "m.space.child"))

(defun neoment-space--name (room-id)
  "Return the name of ROOM-ID for messages.
See `neoment-space--display-name'; the rooms are the hierarchy of the
current space buffer."
  (neoment-space--display-name room-id neoment-space--hierarchy))

(defun neoment-space--reload-buffer (buffer)
  "Reload the space BUFFER when it is still live."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer (neoment-space-reload))))

(defun neoment-space--ancestors (space-id)
  "Return the ids of the known spaces whose subtree holds SPACE-ID.
They are found by walking up the children of the joined rooms, each
space once, so a cycle of spaces ends."
  (let ((visited (make-hash-table :test 'equal))
        (queue (list space-id))
        (ancestors nil))
    (puthash space-id t visited)
    (while queue
      (let ((id (pop queue)))
        (dolist (room (neoment-rooms))
          (let ((parent (neoment-room-id room)))
            (when (and (not (gethash parent visited))
                       (member id (neoment-room-space-rooms room)))
              (puthash parent t visited)
              (push parent ancestors)
              (push parent queue))))))
    ancestors))

(defun neoment-space--add-candidates (space-id rooms)
  "Return the ids of the rooms that can be added to SPACE-ID.
They are the joined rooms and spaces of the user, by activity, except
SPACE-ID itself, the spaces that hold it (adding one would make a
cycle) and its direct children, those listed in the `children_state'
of its entry in the hierarchy ROOMS.  The local children of SPACE-ID
are not excluded: the hierarchy is the server's view, and a cache may
hold children removed since."
  (let* ((root (or (neoment-space--entry space-id rooms) (car rooms)))
         (excluded (append (list space-id)
                           (neoment-space--ancestors space-id)
                           (mapcar (lambda (c) (alist-get 'state_key c))
                                   (alist-get 'children_state root)))))
    (mapcar #'neoment-room-id
            (sort (seq-remove (lambda (r) (member (neoment-room-id r) excluded))
                              (neoment-rooms--member-rooms))
                  #'neoment-rooms--activity<))))

(defun neoment-space-add-room ()
  "Add one of your joined rooms or spaces to the space of this buffer.
You pick the room; direct messages can be added too.  This needs the
permission to manage the rooms of the space."
  (interactive)
  (neoment-space--ensure-buffer)
  (let ((space-id neoment-space--id)
        (buffer (current-buffer)))
    (if (not (neoment-space--may-manage-p space-id))
        (neoment-notify--error neoment-space--no-permission)
      (let ((candidates (neoment-space--add-candidates space-id neoment-space--hierarchy))
            (space-name (neoment-space--name space-id)))
        (if (null candidates)
            (neoment-notify--message "No rooms to add to this space")
          (neoment-rooms-pick
           candidates "Add room to space:"
           (lambda (room-id)
             (let ((name (neoment-room-display-name room-id)))
               (neoment-api-send-state
                space-id "m.space.child" room-id
                `((via . (,(neoment-api-server-name))))
                (lambda (result)
                  (if (plist-get result :error)
                      (neoment-notify--error
                       (concat "Error adding room to space: "
                               (neoment-http-error-message (plist-get result :error))))
                    (neoment-notify--message (format "Added %s to %s" name space-name))
                    (neoment-space--reload-buffer buffer))))))))))))

(defun neoment-space-create-room ()
  "Create a room in the space of this buffer.
The questions are those of `neoment-create-room', and the room may
also be restricted to the members of the space.  The room names the
space as its parent and is added to its children.  This needs
membership of the space, or to have created it in this session, and
the permission to manage its rooms."
  (interactive)
  (neoment-space--ensure-buffer)
  (let ((space-id neoment-space--id)
        (space-name (neoment-space--name neoment-space--id))
        (buffer (current-buffer)))
    (cond
     ((not (neoment-space--member-p space-id))
      (neoment-notify--error "Join this space to create a room in it"))
     ((not (neoment-space--may-manage-p space-id))
      (neoment-notify--error neoment-space--no-permission))
     (t
      (neoment-create--run
       :space-id space-id
       :on-created
       (lambda (room-id name)
         (neoment-api-send-state
          space-id "m.space.child" room-id
          `((via . (,(neoment-api-server-name))))
          (lambda (result)
            (if-let* ((err (plist-get result :error)))
                (progn
                  (neoment-notify--error
                   (format "Created %s, but could not add it to %s: %s"
                           name space-name (neoment-http-error-message err)))
                  (neoment-rooms-open-room-when-free room-id nil name))
              ;; Before the sync echo, so the room list is right now.
              (let ((space (neoment-has-room space-id)))
                (when (and space (neoment-room-add-space-child space room-id))
                  (neoment-rooms-schedule-refresh)))
              (neoment-notify--message (format "Created %s in %s" name space-name))
              (neoment-space--reload-buffer buffer)
              (neoment-rooms-open-room-when-free room-id nil name))))))))))

(defun neoment-space--child-item (root-message)
  "Return the tree item of the current line, when it may be managed.
Show a message and return nil when the line is not an item, when it
is the root (ROOT-MESSAGE), or when the user may not manage the
children of its parent."
  (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
    (cond
     ((null item)
      (neoment-notify--error "No room or space under the cursor")
      nil)
     ((null (plist-get item :parent))
      (neoment-notify--error root-message)
      nil)
     ((not (neoment-space--may-manage-p (plist-get item :parent)))
      (neoment-notify--error neoment-space--no-permission)
      nil)
     (t item))))

(defun neoment-space-remove-room ()
  "Remove the room or space on the current line from its parent space.
The parent is the space it is listed under.  You are asked first.
This needs the permission to manage the rooms of the parent."
  (interactive)
  (neoment-space--ensure-buffer)
  (let ((item (neoment-space--child-item "The space itself cannot be removed")))
    (when item
      (let* ((id (plist-get item :room-id))
             (parent (plist-get item :parent))
             (name (neoment-space--name id))
             (parent-name (neoment-space--name parent))
             (buffer (current-buffer)))
        (when (eq (car (read-multiple-choice (format "Remove %s from %s?" name parent-name)
                                             '((?r "Remove") (?c "Cancel"))))
                  ?r)
          (neoment-api-send-state
           parent "m.space.child" id nil
           (lambda (result)
             (if (plist-get result :error)
                 (neoment-notify--error
                  (concat "Error removing room from space: "
                          (neoment-http-error-message (plist-get result :error))))
               ;; Before the sync echo, so the room list is right now.
               (let ((space (neoment-has-room parent)))
                 (when (and space (neoment-room-remove-space-child space id))
                   (neoment-rooms-schedule-refresh)))
               (neoment-notify--message (format "Removed %s from %s" name parent-name))
               (neoment-space--reload-buffer buffer)))))))))

(defun neoment-space--alist-put (alist key value)
  "Return ALIST with KEY set to VALUE, in place or at the end.
ALIST is changed in place when it has KEY."
  (let ((pair (assq key alist)))
    (if pair
        (progn (setcdr pair value) alist)
      (append alist (list (cons key value))))))

(defun neoment-space-toggle-suggested ()
  "Toggle whether the room or space on the current line is suggested.
It is suggested in its parent, the space it is listed under.  This
needs the permission to manage the rooms of the parent."
  (interactive)
  (neoment-space--ensure-buffer)
  (let ((item (neoment-space--child-item "The space itself cannot be suggested")))
    (when item
      (let* ((id (plist-get item :room-id))
             (parent (plist-get item :parent))
             (name (neoment-space--name id))
             (parent-name (neoment-space--name parent))
             (old (plist-get item :content))
             (content (copy-alist (and (consp old) old)))
             (suggested (not (eq (alist-get 'suggested content) t)))
             (buffer (current-buffer)))
        ;; A key decoded from JSON null is nil, which would be sent as
        ;; an empty object: leave it out.
        (setq content (seq-remove (lambda (pair) (null (cdr pair))) content))
        (setq content (neoment-space--alist-put content 'suggested (if suggested t :false)))
        ;; A child without `via' would be removed.
        (unless (neoment-events--space-child-via-p (alist-get 'via content))
          (setq content (neoment-space--alist-put content 'via
                                                  (list (neoment-api-server-name)))))
        (neoment-api-send-state
         parent "m.space.child" id content
         (lambda (result)
           (if (plist-get result :error)
               (neoment-notify--error
                (concat "Error changing suggested room: "
                        (neoment-http-error-message (plist-get result :error))))
             (neoment-notify--message
              (if suggested
                  (format "Marked %s as suggested in %s" name parent-name)
                (format "%s is no longer suggested in %s" name parent-name)))
             (neoment-space--reload-buffer buffer))))))))

;;;; Creating spaces

(defconst neoment-space--bad-address
  "The space address must be a name like my-space, without # or :server"
  "Message shown when the address of a new public space is invalid.")

(defun neoment-space--read-new-space (&optional parent-name)
  "Ask for the name, topic, visibility and address of a new space.
With PARENT-NAME, the name of the space the new one is created in,
the visibility also offers \"space members\", listed first: members
of that space can join without an invite.  Return the plist (:name
:topic :public :restricted :alias); the name, topic and address are
trimmed, and the address is asked, and non-nil, only for a public
space.  Signal a user error, right after its prompt, when the name is
empty or the address is empty or holds `#', `:' or whitespace."
  (let ((name (string-trim (read-string "Space name: "))))
    (when (string-empty-p name)
      (user-error "The space name cannot be empty"))
    (let* ((topic (string-trim (read-string "Space topic (empty to skip): ")))
           (visibility
            (car (read-multiple-choice
                  "Space visibility:"
                  (append
                   (and parent-name
                        `((?s "space members"
                              ,(format "Members of %s can join" parent-name))))
                   '((?i "invite only") (?p "public"))))))
           (public (eq visibility ?p))
           (restricted (eq visibility ?s))
           (alias (and public
                       (string-trim (read-string "Space address (e.g. my-space): ")))))
      (when (and public (or (string-empty-p alias)
                            (string-match-p "[#:[:space:]]" alias)))
        (user-error neoment-space--bad-address))
      (list :name name :topic topic :public public :restricted restricted
            :alias alias))))

(defun neoment-space--create-body (options &optional parent)
  "Return the `createRoom' body of a new space from the plist OPTIONS.
OPTIONS is as returned by `neoment-space--read-new-space'.  With
PARENT, a space id, the body's `initial_state' holds a canonical
`m.space.parent' event pointing at PARENT through the user's server,
and, when OPTIONS is :restricted, a restricted `m.room.join_rules'
event letting the members of PARENT join."
  (let ((public (plist-get options :public))
        (topic (plist-get options :topic)))
    (append
     `((name . ,(plist-get options :name)))
     (and (stringp topic) (not (string-empty-p topic))
          `((topic . ,topic)))
     `((preset . ,(if public "public_chat" "private_chat"))
       (visibility . ,(if public "public" "private")))
     (and public `((room_alias_name . ,(plist-get options :alias))))
     '((creation_content . ((type . "m.space")))
       (power_level_content_override . ((events_default . 100))))
     (and parent
          `((initial_state
             . ,(vconcat
                 `(((type . "m.space.parent")
                    (state_key . ,parent)
                    (content . ((via . [,(neoment-api-server-name)])
                                (canonical . t)))))
                 (and (plist-get options :restricted)
                      `(((type . "m.room.join_rules")
                         (state_key . "")
                         (content . ((join_rule . "restricted")
                                     (allow . [((type . "m.room_membership")
                                                (room_id . ,parent))])))))))))))))

(defun neoment-space--create (options parent callback)
  "Create the space described by the plist OPTIONS.
PARENT, when non-nil, is the id of the space it is created in (see
`neoment-space--create-body').  On success CALLBACK is called with the
id of the new space; on failure the error is shown."
  (neoment-notify--message (format "Creating space %s..." (plist-get options :name)))
  (neoment-api-create-room
   (neoment-space--create-body options parent)
   (lambda (result)
     (if (plist-get result :error)
         (neoment-notify--error
          (concat "Error creating space: "
                  (neoment-http-error-message (plist-get result :error))))
       (let ((id (plist-get result :ok)))
         (push (cons (neoment-user-id) id) neoment-space--created)
         (funcall callback id))))))

(defun neoment-space--member-p (id)
  "Return non-nil when the user is a member of the space ID.
A space the user created in this session and that sync has not
delivered yet counts as joined; any other room unknown locally, such
as a previewed space, does not."
  (or (neoment-room-is-member-p id)
      (and (not (neoment-has-room id))
           (member (cons (neoment-user-id) id) neoment-space--created)
           t)))

;;;###autoload
(defun neoment-create-space ()
  "Create a new space and open it.
You are asked for its name, an optional topic and whether it is
invite only or public; a public space also needs an address, such as
my-space, and is listed in the room directory of your server."
  (interactive)
  (if (not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in")
    (let* ((options (neoment-space--read-new-space))
           (name (plist-get options :name)))
      (neoment-space--create
       options nil
       (lambda (id)
         (neoment-notify--message (format "Created space %s" name))
         (neoment-rooms-open-room-when-free id t name))))))

(defun neoment-space-create-subspace ()
  "Create a new space inside the space of this buffer and open it.
You are asked as by `neoment-create-space', and the visibility also
offers \"space members\": members of the space of this buffer can join
without an invite.  This needs membership of
the space, or to have created it in this session, and the permission
to manage its rooms."
  (interactive)
  (neoment-space--ensure-buffer)
  (let ((parent neoment-space--id)
        (buffer (current-buffer)))
    (cond
     ((not (neoment-space--member-p parent))
      (neoment-notify--error "Join this space to create a subspace in it"))
     ((not (neoment-space--may-manage-p parent))
      (neoment-notify--error neoment-space--no-permission))
     (t
      (let* ((parent-name (neoment-space--name parent))
             (options (neoment-space--read-new-space parent-name))
             (name (plist-get options :name)))
        (neoment-space--create
         options parent
         (lambda (id)
           (neoment-api-send-state
            parent "m.space.child" id
            `((via . (,(neoment-api-server-name))))
            (lambda (result)
              (if (plist-get result :error)
                  (neoment-notify--error
                   (format "Created space %s, but could not add it to %s: %s"
                           name parent-name
                           (neoment-http-error-message (plist-get result :error))))
                ;; Before the sync echo, so the room list nests it once
                ;; sync delivers the new space.
                (let ((space (neoment-has-room parent)))
                  (when (and space (neoment-room-add-space-child space id))
                    (neoment-rooms-schedule-refresh)))
                (neoment-notify--message (format "Created space %s in %s" name parent-name))
                (neoment-space--reload-buffer buffer))
              (neoment-rooms-open-room-when-free id t name))))))))))

(defun neoment-space-open-avatar ()
  "Open the space avatar with the attachment handler."
  (interactive)
  (let ((avatar neoment-space--avatar))
    (if (not (neoment-events-mxc-p avatar))
        (neoment-notify--message "No avatar image to open")
      (neoment-media-open-image avatar (neoment-space--display-name
                                        neoment-space--id neoment-space--hierarchy)
                                'avatar))))

(defun neoment-space-toggle-avatar-zoom ()
  "Toggle the space avatar between 16x8 and the window size."
  (interactive)
  (let ((pos (neoment-space--avatar-pos)))
    (if (not pos)
        (neoment-notify--message "No avatar image to zoom")
      (let* ((zoomed (not neoment-space--avatar-zoomed))
             (image (neoment-space--avatar-image neoment-space--avatar-file zoomed)))
        (if (not image)
            (neoment-notify--message "Cannot zoom the avatar image")
          (setq neoment-space--avatar-zoomed zoomed)
          ;; Swap the image in place, so point does not move.
          (let ((inhibit-read-only t))
            (put-text-property pos (1+ pos) 'display image)))))))

(defun neoment-space-quit ()
  "Kill the space buffer."
  (interactive)
  (neoment-space--ensure-buffer)
  (kill-buffer (current-buffer)))

(provide 'neoment-space)
;;; neoment-space.el ends here
