;;; neoment-room-info.el --- Room information buffer  -*- lexical-binding: t; -*-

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

;; A buffer with information about a room: type, access, history
;; visibility, guest access, topic, space, status toggles, links,
;; members and avatar.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-events)
(require 'neoment-notify)
(require 'neoment-rooms)
(require 'neoment-media)
(require 'neoment-moderation)

(declare-function neoment-join "neoment-room" (target))

(defvar-local neoment-room-info--members-expanded nil
  "Non-nil when the member list is expanded.")

(defvar-local neoment-room-info--avatar-zoomed nil
  "Non-nil when the avatar is shown at window size.")

(defvar-local neoment-room-info--avatar-shown nil
  "Non-nil when the avatar image is displayed.")

;;;; Rendering

(defun neoment-room-info--room (room-id)
  "Return the joined or invited room ROOM-ID."
  (or (neoment-has-room room-id) (neoment-has-invited-room room-id)))

(defun neoment-room-info--title (name width)
  "Return NAME centred in a rule WIDTH columns wide."
  (let* ((n (max 0 (- width (string-width name) 2)))
         (deco 'neoment-header-decoration))
    (concat (propertize (concat (make-string (floor n 2) ?─) " ") 'face deco)
            (propertize name 'face 'neoment-rooms-title)
            (propertize (concat " " (make-string (- n (floor n 2)) ?─)) 'face deco))))

(defun neoment-room-info--status (active icon label key)
  "Return a status line for LABEL with ICON, toggled by KEY, ACTIVE or not."
  (let ((hint (propertize (format "  [%s] toggle" key) 'face 'neoment-comment)))
    (concat (if active
                (neoment-faces-bubble (format " %s %s " icon label) t)
              (propertize (format "  %s %s " icon label) 'face 'neoment-comment))
            hint)))

(defun neoment-room-info--named (room ids)
  "Return (ID . NAME-OR-NIL) for the user IDS of ROOM, sorted by name.
Names are the display names in ROOM."
  (let* ((room-id (and (neoment-room-p room) (neoment-room-id room)))
         (members (mapcar (lambda (id)
                            (cons id (and (neoment-has-display-name id room-id)
                                          (neoment-display-name id room-id))))
                          ids)))
    (sort members (lambda (a b)
                    (string< (downcase (or (cdr a) (car a)))
                             (downcase (or (cdr b) (car b))))))))

(defun neoment-room-info--members (room)
  "Return (ID . NAME-OR-NIL) for the members of ROOM, sorted by name.
Names are the display names in ROOM."
  (neoment-room-info--named
   room (and (neoment-room-p room) (neoment-room-members-list room))))

(defun neoment-room-info--role-label (room user-id)
  "Return the role label of USER-ID in the joined ROOM, or nil.
It is \"Creator\" for a recorded creator, \"Admin\" for level 100 or
more, \"Mod\" for 50 to 99, and \"Level N\" for another level that
differs from `users_default' (or 0).  Unknown power levels give none."
  (let ((levels (neoment-room-power-levels room)))
    (when levels
      (let ((level (neoment-room-member-level room user-id)))
        (cond
         ((eq level 'creator) "Creator")
         ((>= level 100) "Admin")
         ((>= level 50) "Mod")
         ((/= level (or (plist-get levels :users-default) 0))
          (format "Level %d" level)))))))

(defun neoment-room-info--member-line (room member membership)
  "Return the line of MEMBER, (ID . NAME-OR-NIL), in ROOM.
MEMBERSHIP is \"join\", \"invite\" or \"ban\".  The line carries
the `neoment-member' (the user id) and `neoment-membership' text
properties, and ends with the member's role label, if any."
  (let* ((id (car member))
         (label (and (neoment-room-p room) (neoment-room-info--role-label room id)))
         (line (concat (if (cdr member)
                           (concat "  - " (cdr member) " "
                                   (propertize (format "(%s)" id) 'face 'neoment-comment))
                         (concat "  - " id))
                       (if label
                           (concat " " (propertize (format "[%s]" label)
                                                   'face 'neoment-room-info-role))
                         ""))))
    (add-text-properties 0 (length line)
                         (list 'neoment-member id 'neoment-membership membership)
                         line)
    line))

(defconst neoment-room-info--members-hint
  "[RET] actions [k] kick [b] ban [u] unban [P] power level [I] invite"
  "Hint line shown under the expanded members header.")

(cl-defun neoment-room-info-render (room-id &key (width 50) expanded)
  "Return the room information text of ROOM-ID.
WIDTH is the window width.  EXPANDED shows the member list."
  (let* ((room (neoment-room-info--room room-id))
         (invited (neoment-invited-room-p room))
         (topic (if invited (neoment-invited-room-topic room) (neoment-room-topic room)))
         (avatar (if invited (neoment-invited-room-avatar-url room) (neoment-room-avatar-url room)))
         (space (and (not invited) (neoment-room-space-name room-id)))
         (aliases (and (not invited) (neoment-room-aliases room)))
         (members (neoment-room-info--members room))
         (lines nil))
    (cl-flet ((add (&rest strings) (dolist (s strings) (push s lines))))
      (add (neoment-room-info--title (neoment-room-display-name room-id) width))
      (add (propertize (cond
                        ((and invited (neoment-events-mxc-p avatar))
                         "Room avatar [o] open with attachment handler")
                        (invited "No image")
                        ((neoment-events-mxc-p avatar)
                         "Room avatar [o] open [O] set [C] paste [D] remove")
                        ;; An avatar that is not mxc:// cannot be shown,
                        ;; but it can still be removed.
                        ((and (stringp avatar) (not (string-empty-p avatar)))
                         "Unsupported avatar [O] set [C] paste [D] remove")
                        (t "No image [O] set [C] paste"))
                       'face 'neoment-comment 'neoment-avatar t))
      (add (concat "Room Type: "
                   (cond ((and (not invited) (neoment-room-is-space room-id)) "Space")
                         ((and (not invited) (neoment-room-is-direct room)) "Direct Message")
                         (t "Room"))))
      (unless invited
        (add (concat "Access: "
                     (neoment-join-rules-access-label (neoment-room-join-rules room))
                     (propertize " [J] change" 'face 'neoment-comment)))
        (add (concat "History: "
                     (neoment-moderation-history-visibility-label
                      (neoment-room-history-visibility room))
                     (propertize " [H] change" 'face 'neoment-comment)))
        (add (concat "Guests: "
                     (neoment-moderation-guest-access-label
                      (neoment-room-guest-access room))
                     (propertize " [G] change" 'face 'neoment-comment))))
      (add "")
      (when (and topic (not (string-empty-p topic)))
        (add "Topic:")
        (dolist (line (split-string topic "\n"))
          (when (string-match-p "[^[:space:]]" line) (add line)))
        (add ""))
      (when space
        (add (concat "Space: " space) ""))
      (add "Status:"
           (neoment-room-info--status (and (not invited) (neoment-room-is-favorite room))
                                      (neoment-icon 'favorite) "Favorite" "a")
           (neoment-room-info--status (and (not invited) (neoment-room-is-lowpriority room))
                                      (neoment-icon 'low_priority) "Low Priority" "l"))
      (unless invited
        (add (neoment-room-info--status (neoment-room-is-direct room)
                                        (neoment-icon 'people) "Direct Message" "d")))
      (add ""
           (propertize "── Links ──" 'face 'neoment-section-title)
           (concat "Room ID: " room-id))
      (when aliases
        (add "Aliases:")
        (dolist (alias aliases) (add (concat "  - " alias))))
      (add "")
      (if (not expanded)
          (add (propertize (format "── Members (%d) ── [Tab to expand]" (length members))
                           'face 'neoment-section-title))
        (add (propertize (format "── Members (%d) ──" (length members))
                         'face 'neoment-section-title)
             (propertize neoment-room-info--members-hint 'face 'neoment-comment))
        (dolist (member members)
          (add (neoment-room-info--member-line room member "join")))
        (unless invited
          (pcase-dolist (`(,title ,membership ,ids)
                         `(("Invited" "invite" ,(neoment-room-invited-list room))
                           ("Banned" "ban" ,(neoment-room-banned-list room))))
            (when ids
              (add (propertize (format "── %s (%d) ──" title (length ids))
                               'face 'neoment-section-title))
              (dolist (member (neoment-room-info--named room ids))
                (add (neoment-room-info--member-line room member membership))))))))
    (string-join (nreverse lines) "\n")))

;;;; Buffer

(defvar-keymap neoment-room-info-mode-map
  :doc "Keymap of `neoment-room-info-mode'."
  :parent special-mode-map
  "TAB" #'neoment-room-info-toggle-members
  "<tab>" #'neoment-room-info-toggle-members
  "a" #'neoment-room-info-toggle-favorite
  "l" #'neoment-room-info-toggle-low-priority
  "d" #'neoment-room-info-toggle-direct
  "o" #'neoment-room-info-open-avatar
  "z" #'neoment-room-info-toggle-avatar-zoom
  "O" #'neoment-room-info-set-avatar
  "C" #'neoment-room-info-set-avatar-from-clipboard
  "D" #'neoment-room-info-remove-avatar
  "RET" #'neoment-room-info-member-actions
  "k" #'neoment-room-info-kick
  "b" #'neoment-room-info-ban
  "u" #'neoment-room-info-unban
  "P" #'neoment-room-info-set-power-level
  "I" #'neoment-room-info-invite
  "E" #'neoment-room-info-set-name
  "T" #'neoment-room-info-set-topic
  "J" #'neoment-room-info-set-join-rule
  "H" #'neoment-room-info-set-history-visibility
  "G" #'neoment-room-info-toggle-guest-access
  "q" #'neoment-room-info-quit
  "g" #'revert-buffer
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "?" #'describe-mode)

(define-derived-mode neoment-room-info-mode special-mode "Neoment Info"
  "Major mode for Neoment room information buffers.

\\{neoment-room-info-mode-map}"
  (setq-local buffer-undo-list t
              revert-buffer-function (lambda (&rest _) (neoment-room-info-render-buffer)))
  (visual-line-mode 1))

(defun neoment-room-info--show-avatar (file)
  "Display the avatar FILE under the title of the current buffer."
  (let* ((window (get-buffer-window (current-buffer)))
         (size (and window (neoment-media-avatar-size
                            window neoment-room-info--avatar-zoomed)))
         (image (and size
                     (ignore-errors
                       (create-image file nil nil
                                     :max-width (car size)
                                     :max-height (cdr size))))))
    (when image
      (neoment-room-info--insert-avatar-line image))))

(defun neoment-room-info--insert-avatar-line (image)
  "Insert a line showing IMAGE under the title of the current buffer.
The line carries the `neoment-avatar-image' text property, so that
re-rendering can leave it out of the line number of point."
  (let ((pos (text-property-any (point-min) (point-max) 'neoment-avatar t))
        (inhibit-read-only t))
    (when pos
      (save-excursion
        (goto-char pos)
        (insert (propertize " " 'display image 'neoment-avatar-image t)
                (propertize "\n" 'neoment-avatar-image t)))
      (setq neoment-room-info--avatar-shown t))))

(defun neoment-room-info--logical-line ()
  "Return the line number of point, not counting the avatar image line.
The avatar line is inserted after rendering, when the image arrives, so
a rendered buffer starts without it; counting it would move point one
line down on every re-render."
  (let ((line (line-number-at-pos))
        (avatar (text-property-any (point-min) (point-max)
                                   'neoment-avatar-image t)))
    (if (and avatar (< avatar (line-beginning-position)))
        (1- line)
      line)))

(defun neoment-room-info--goto-member (member)
  "Move to the line of MEMBER, (USER-ID . MEMBERSHIP), when it is shown.
Return non-nil when found."
  (let ((pos (point-min))
        found)
    (while (and (not found) pos (< pos (point-max)))
      (if (equal (cons (get-text-property pos 'neoment-member)
                       (get-text-property pos 'neoment-membership))
                 member)
          (setq found pos)
        (setq pos (next-single-property-change pos 'neoment-member))))
    (when found
      (goto-char found)
      (forward-line 0)
      t)))

(defun neoment-room-info-render-buffer ()
  "Re-render the current room information buffer.
Point stays on the line of the member it was on, when that member is
still listed, and otherwise on the same line number, the avatar image
line left out; see `neoment-room-info--logical-line'."
  (let* ((window (get-buffer-window (current-buffer)))
         (line (neoment-room-info--logical-line))
         (member (neoment-room-info--line-member))
         (inhibit-read-only t)
         (neoment--bubble-edges (neoment-faces-bubble-edges)))
    (when (neoment-room-info--room neoment--room-id)
      (erase-buffer)
      (insert (neoment-room-info-render neoment--room-id
                                        :width (if window (window-width window) 50)
                                        :expanded neoment-room-info--members-expanded))
      (goto-char (point-min))
      (unless (and member (neoment-room-info--goto-member member))
        (forward-line (1- line)))
      (setq neoment-room-info--avatar-shown nil)
      (let ((avatar (neoment-room-info--avatar-url neoment--room-id))
            (room-id neoment--room-id)
            (buffer (current-buffer)))
        (when (and window (display-graphic-p (window-frame window))
                   (neoment-events-mxc-p avatar))
          (neoment-media-image-file
           avatar (lambda (result)
                    ;; The avatar may have been set or removed while it
                    ;; was downloading; a stale image is not shown.
                    (when (and (plist-get result :ok) (buffer-live-p buffer)
                               (equal avatar (neoment-room-info--avatar-url room-id)))
                      (with-current-buffer buffer
                        (neoment-room-info--show-avatar (plist-get result :ok)))))))))))

(defun neoment-room-info--avatar-url (room-id)
  "Return the current avatar URL of ROOM-ID, joined or invited, or nil."
  (when-let* ((room (neoment-room-info--room room-id)))
    (if (neoment-invited-room-p room)
        (neoment-invited-room-avatar-url room)
      (neoment-room-avatar-url room))))

(defun neoment-room-info-buffer-name (room-id)
  "Return the room information buffer name of ROOM-ID."
  (format "*neoment-room-info: %s*" (neoment-room-display-name-with-space room-id)))

(defun neoment-room-info--buffer (room-id)
  "Return the room information buffer of ROOM-ID, or nil."
  (seq-find (lambda (b)
              (and (eq (buffer-local-value 'major-mode b) 'neoment-room-info-mode)
                   (equal (buffer-local-value 'neoment--room-id b) room-id)))
            (buffer-list)))

(defun neoment-room-info-refresh (room-id)
  "Re-render the room information buffer of ROOM-ID, if one is open."
  (let ((buffer (neoment-room-info--buffer room-id)))
    (when (buffer-live-p buffer)
      ;; Render in the buffer's window, so its window point keeps the line.
      (if-let* ((window (get-buffer-window buffer t)))
          (with-selected-window window (neoment-room-info-render-buffer))
        (with-current-buffer buffer (neoment-room-info-render-buffer))))))

(defun neoment-room-info-open (room-id &optional beside)
  "Show information about ROOM-ID.
With BESIDE, use a 50-column window to the right."
  (let ((buffer (neoment-room-info--buffer room-id)))
    (unless buffer
      (setq buffer (generate-new-buffer (neoment-room-info-buffer-name room-id)))
      (with-current-buffer buffer
        (neoment-room-info-mode)
        (setq neoment--room-id room-id)))
    (if beside
        (let ((window (or (get-buffer-window buffer)
                          (display-buffer buffer '((display-buffer-in-direction)
                                                   (direction . right)
                                                   (window-width . 50))))))
          (when window (select-window window)))
      (switch-to-buffer buffer))
    (with-current-buffer buffer (neoment-room-info-render-buffer))
    (when-let* ((room (neoment-has-room room-id)))
      (unless (neoment-room-join-rules room)
        (neoment-moderation-fetch-join-rules
         room-id (lambda (_result) (neoment-room-info-refresh room-id))))
      (neoment-moderation-fetch-members
       room-id (lambda (result)
                 (unless (plist-get result :error)
                   (neoment-room-info-refresh room-id))))
      ;; Not known for a room joined before they were kept, or restored
      ;; from an older cache.  Each fetch re-renders this buffer once it
      ;; records a value; a failed fetch leaves it unknown, silently.
      (unless (neoment-room-history-visibility room)
        (neoment-moderation--fetch-history-visibility room-id #'ignore))
      (unless (neoment-room-guest-access room)
        (neoment-moderation--fetch-guest-access room-id #'ignore)))
    buffer))

;;;; Actions

(defun neoment-room-info-toggle-members ()
  "Expand or collapse the member list."
  (interactive)
  (setq neoment-room-info--members-expanded (not neoment-room-info--members-expanded))
  (neoment-room-info-render-buffer))

(defun neoment-room-info--toggle (tag)
  "Toggle TAG (a tag name or `direct') on the room of the current buffer."
  (let ((room-id neoment--room-id)
        (buffer (current-buffer)))
    (cond
     ((neoment-has-invited-room room-id)
      (neoment-notify--message "Cannot modify status for invited rooms"))
     ((eq tag 'direct)
      (neoment-rooms-toggle-direct-on room-id)
      (neoment-room-info-render-buffer))
     (t (neoment-rooms-toggle-tag
         tag room-id
         (lambda ()
           (when (buffer-live-p buffer)
             (with-current-buffer buffer (neoment-room-info-render-buffer)))))))))

(defun neoment-room-info-toggle-favorite ()
  "Toggle whether the room is a favourite."
  (interactive)
  (neoment-room-info--toggle "m.favourite"))

(defun neoment-room-info-toggle-low-priority ()
  "Toggle whether the room is low priority."
  (interactive)
  (neoment-room-info--toggle "m.lowpriority"))

(defun neoment-room-info-toggle-direct ()
  "Toggle, locally, whether the room is a direct message."
  (interactive)
  (neoment-room-info--toggle 'direct))

(defun neoment-room-info-open-avatar ()
  "Open the room avatar with the attachment handler."
  (interactive)
  (let* ((room (neoment-room-info--room neoment--room-id))
         (avatar (if (neoment-invited-room-p room)
                     (neoment-invited-room-avatar-url room)
                   (neoment-room-avatar-url room))))
    (if (not (neoment-events-mxc-p avatar))
        (neoment-notify--message "No avatar image to open")
      (neoment-media-open-image avatar (neoment-room-display-name neoment--room-id)
                                'avatar))))

(defun neoment-room-info-toggle-avatar-zoom ()
  "Toggle the avatar between 16x8 and the window size."
  (interactive)
  (if (not neoment-room-info--avatar-shown)
      (neoment-notify--message "No avatar image to zoom")
    (setq neoment-room-info--avatar-zoomed (not neoment-room-info--avatar-zoomed))
    (neoment-room-info-render-buffer)))

;;;; Moderation

(defun neoment-room-info--line-member ()
  "Return (USER-ID . MEMBERSHIP) of the member on the current line, or nil.
MEMBERSHIP is \"join\", \"invite\" or \"ban\"."
  (let ((id (get-text-property (line-beginning-position) 'neoment-member)))
    (and id (cons id (get-text-property (line-beginning-position)
                                        'neoment-membership)))))

(defun neoment-room-info--line-user ()
  "Return the user id of the member on the current line, or nil."
  (car (neoment-room-info--line-member)))

(defun neoment-room-info-kick ()
  "Kick the member on the current line, or revoke their invitation.
Off a member line, read the member with `completing-read'."
  (interactive)
  (neoment-moderation-kick neoment--room-id (neoment-room-info--line-user)))

(defun neoment-room-info-ban ()
  "Ban the member on the current line.
Off a member line, read the member with `completing-read'."
  (interactive)
  (neoment-moderation-ban neoment--room-id (neoment-room-info--line-user)))

(defun neoment-room-info-unban ()
  "Unban the user on the current line of the Banned section.
Elsewhere, read one of the banned users with `completing-read'."
  (interactive)
  (let ((member (neoment-room-info--line-member)))
    (neoment-moderation-unban neoment--room-id
                              (and (equal (cdr member) "ban") (car member)))))

(defun neoment-room-info-set-power-level ()
  "Set the power level of the member on the current line.
Off a member line, read the member with `completing-read'."
  (interactive)
  (neoment-moderation-set-power-level neoment--room-id
                                      (neoment-room-info--line-user)))

(defun neoment-room-info-invite ()
  "Invite a user to the room, read with `completing-read'."
  (interactive)
  (neoment-moderation-invite neoment--room-id))

(defun neoment-room-info-set-name ()
  "Change the name of the room."
  (interactive)
  (neoment-moderation-set-name neoment--room-id))

(defun neoment-room-info-set-topic ()
  "Change the topic of the room."
  (interactive)
  (neoment-moderation-set-topic neoment--room-id))

(defun neoment-room-info-set-join-rule ()
  "Change who can join the room."
  (interactive)
  (neoment-moderation-set-join-rule neoment--room-id))

(defun neoment-room-info-set-history-visibility ()
  "Change who can read the room's messages sent from now on."
  (interactive)
  (neoment-moderation-set-history-visibility neoment--room-id))

(defun neoment-room-info-toggle-guest-access ()
  "Change whether guest accounts may join the room.
Guests only get in without an invite while the room is public."
  (interactive)
  (neoment-moderation-set-guest-access neoment--room-id))

(defun neoment-room-info-set-avatar ()
  "Set the room avatar from an image file."
  (interactive)
  (neoment-moderation-set-avatar neoment--room-id))

(defun neoment-room-info-set-avatar-from-clipboard ()
  "Set the room avatar from the clipboard image."
  (interactive)
  (neoment-moderation-set-avatar-from-clipboard neoment--room-id))

(defun neoment-room-info-remove-avatar ()
  "Remove the room avatar, after confirming."
  (interactive)
  (neoment-moderation-remove-avatar neoment--room-id))

(defun neoment-room-info--open-direct-message (user-id)
  "Open the direct message with USER-ID, creating it when there is none."
  (require 'neoment-room)
  (neoment-join user-id))

(defun neoment-room-info--copy-user-id (user-id)
  "Add USER-ID to the kill ring."
  (kill-new user-id)
  (neoment-notify--message (format "Copied %s" user-id)))

(defun neoment-room-info--member-actions (user-id membership)
  "Return the actions for USER-ID, whose membership is MEMBERSHIP.
The result is an alist (LABEL . FUNCTION), each FUNCTION taking the
room id and USER-ID."
  (let ((copy (cons "Copy user id"
                    (lambda (_room-id user) (neoment-room-info--copy-user-id user))))
        (level (cons "Set power level" #'neoment-moderation-set-power-level))
        (dm (cons "Open direct message"
                  (lambda (_room-id user) (neoment-room-info--open-direct-message user))))
        (ban (cons "Ban" #'neoment-moderation-ban)))
    (cond
     ((equal user-id (neoment-user-id)) (list level copy))
     ((equal membership "ban")
      (list (cons "Unban" #'neoment-moderation-unban) copy))
     ((equal membership "invite")
      (list dm (cons "Revoke invitation" #'neoment-moderation-kick) ban level copy))
     (t (list dm (cons "Kick" #'neoment-moderation-kick) ban level copy)))))

(defun neoment-room-info-member-actions ()
  "Choose an action for the member on the current line and run it.
The actions offered depend on the member's membership; they are read
with `completing-read'."
  (interactive)
  (let ((member (neoment-room-info--line-member))
        (room-id neoment--room-id))
    (if (null member)
        (neoment-notify--message "No member on this line")
      (let* ((user (car member))
             (actions (neoment-room-info--member-actions user (cdr member)))
             (choice (completing-read
                      (format "Action for %s: "
                              (neoment-moderation--member-label room-id user))
                      (mapcar #'car actions) nil t))
             (action (cdr (assoc choice actions))))
        (when action
          (funcall action room-id user))))))

(defun neoment-room-info-quit ()
  "Kill the room information buffer and close its window.
A window created to show the buffer is deleted; a window that already
existed shows its previous buffer again."
  (interactive)
  (quit-window t))

(provide 'neoment-room-info)
;;; neoment-room-info.el ends here
