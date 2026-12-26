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

;; A buffer with information about a room: type, version, access, history
;; visibility, guest access, encryption, topic, space, status toggles,
;; links (with the room's addresses and its room directory status),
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
(declare-function neoment-set-room-display-name "neoment-profile" ())
(declare-function neoment-set-room-avatar "neoment-profile" (&optional reset))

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
                ;; The hint shares the bubble's row, so it is measured too.
                (neoment-faces-measured-bubble (format " %s %s " icon label) t hint)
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
properties, and ends with the member's role label, if any, then
` (ignored)' when the member is ignored."
  (let* ((id (car member))
         (label (and (neoment-room-p room) (neoment-room-info--role-label room id)))
         (line (concat (if (cdr member)
                           (concat "  - " (cdr member) " "
                                   (propertize (format "(%s)" id) 'face 'neoment-comment))
                         (concat "  - " id))
                       (if label
                           (concat " " (propertize (format "[%s]" label)
                                                   'face 'neoment-room-info-role))
                         "")
                       (if (neoment-user-ignored-p id)
                           (concat " " (propertize "(ignored)" 'face 'neoment-comment))
                         ""))))
    (add-text-properties 0 (length line)
                         (list 'neoment-member id 'neoment-membership membership)
                         line)
    line))

(defconst neoment-room-info--members-hint
  "[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite"
  "Hint line shown under the expanded members header.")

(defconst neoment-room-info--addresses-hint
  "[RET] address actions [m] main [p] alternatives [D] remove"
  "Hint line shown at the end of the Links section of a joined room.")

(defconst neoment-room-info--permissions-hint
  "[RET] change [S] change a permission [!] toggle read-only"
  "Hint line shown under the Permissions header.")

(defun neoment-room-info--permissions (room)
  "Return the lines of the Permissions section of the joined ROOM.
The section starts with a `Your level:' line giving the user's own
level, which is not a permission line.  Each permission line carries
the permission label as its `neoment-permission' property.  Unknown
power levels give `Permissions unknown' only."
  (let ((levels (neoment-room-power-levels room)))
    (append
     (list (propertize "── Permissions ──" 'face 'neoment-section-title)
           (propertize neoment-room-info--permissions-hint 'face 'neoment-comment))
     (if (null levels)
         (list "Permissions unknown")
       (cons
        (concat "Your level: "
                (neoment-moderation-level-label (neoment-room-user-level room)
                                                (plist-get levels :users-default)))
        (mapcar (lambda (permission)
                  (let ((label (plist-get permission :label)))
                    (propertize
                     (format "%s: %s" label
                             (neoment-moderation-level-label
                              (neoment-moderation--permission-level permission levels)
                              (plist-get levels :users-default)))
                     'neoment-permission label)))
                neoment-moderation-permissions))))))

(defun neoment-room-info--address-line (text alias)
  "Return the line TEXT carrying ALIAS as its `neoment-address' property."
  (propertize text 'neoment-address alias))

(defun neoment-room-info--links (room)
  "Return the address lines of the Links section of the joined ROOM.
They show the main address, the alternative addresses, the local
addresses and whether the room is in the room directory, then a hint.
Address lines carry their address as the `neoment-address' property."
  (let* ((canonical (neoment-room-canonical-alias room))
         (main (plist-get canonical :alias))
         (alt (plist-get canonical :alt))
         (local (neoment-room-local-aliases room))
         (visibility (neoment-room-directory-visibility room))
         (lines nil))
    (cl-flet ((add (line) (push line lines))
              (hint (text) (propertize text 'face 'neoment-comment)))
      (add (cond (main (neoment-room-info--address-line
                        (concat "Main address: " main) main))
                 (canonical "Main address: None")
                 (t "Main address: Unknown")))
      (when alt
        (add "Alternative addresses:")
        (dolist (alias alt)
          (add (neoment-room-info--address-line (concat "  - " alias) alias))))
      (add (concat "Local addresses:" (if (listp local) "" " Unknown")
                   (hint " [A] add")))
      (when (listp local)
        (dolist (alias local)
          (add (neoment-room-info--address-line (concat "  - " alias) alias))))
      (add (concat "Room directory: "
                   (pcase visibility
                     ("public" "Published")
                     ("private" "Not published")
                     (_ "Unknown"))
                   (hint " [V] toggle")))
      (add (hint neoment-room-info--addresses-hint)))
    (nreverse lines)))

(defun neoment-room-info--my-name-line (room-id)
  "Return the `My name here:' line of the joined room ROOM-ID.
It shows the user's name in the room, then the global profile name when
the room has its own, different, name.  An unknown global name is
fetched; the room info buffers re-render once it arrives."
  (let* ((user (neoment-user-id))
         (room-name (neoment--room-member-name user room-id))
         (entry (and user (gethash user (neoment-client-display-names neoment--client))))
         (global (and (stringp (car entry)) (car entry))))
    (unless entry
      ;; Starts the profile fetch.
      (neoment-display-name user))
    (concat "My name here: " (or room-name global user)
            (if (and room-name global (not (equal room-name global)))
                (propertize (format " (profile: %s)" global) 'face 'neoment-comment)
              "")
            (propertize " [n] change [M] avatar" 'face 'neoment-comment))))

(defun neoment-room-info--version-line (room)
  "Return the `Room version:' line of the joined ROOM.
The version is followed by \" (unstable)\" when the server's
capabilities list it as unstable, then by the upgrade hint when the
upgrade is offered (see `neoment-moderation--may-upgrade-p')."
  (let ((version (neoment-room-room-version room)))
    (concat "Room version: " (or version "Unknown")
            (if (neoment-moderation-room-version-unstable-p version) " (unstable)" "")
            (if (neoment-moderation--may-upgrade-p room)
                (propertize " [^] upgrade" 'face 'neoment-comment)
              ""))))

(cl-defun neoment-room-info-render (room-id &key (width 50) expanded)
  "Return the room information text of ROOM-ID.
WIDTH is the window width.  EXPANDED shows the member list."
  (let* ((room (neoment-room-info--room room-id))
         (invited (neoment-invited-room-p room))
         (topic (if invited (neoment-invited-room-topic room) (neoment-room-topic room)))
         (avatar (if invited (neoment-invited-room-avatar-url room) (neoment-room-avatar-url room)))
         (space (and (not invited) (neoment-room-space-name room-id)))
         (aliases (and invited (neoment-invited-room-alias room)
                       (list (neoment-invited-room-alias room))))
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
        (add (neoment-room-info--version-line room))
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
                     (propertize " [G] change" 'face 'neoment-comment)))
        (add (concat "Encryption: " (pcase (neoment-room-encryption room)
                                      ('encrypted "Encrypted")
                                      ('unencrypted "Not encrypted")
                                      (_ "Unknown"))))
        (add (neoment-room-info--my-name-line room-id)))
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
      (if invited
          (when aliases
            (add "Aliases:")
            (dolist (alias aliases) (add (concat "  - " alias))))
        (apply #'add (neoment-room-info--links room))
        (add "")
        (apply #'add (neoment-room-info--permissions room)))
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
  "A" #'neoment-room-info-add-address
  "m" #'neoment-room-info-set-main-address
  "p" #'neoment-room-info-set-alt-addresses
  "V" #'neoment-room-info-toggle-directory
  "RET" #'neoment-room-info-member-actions
  "k" #'neoment-room-info-kick
  "b" #'neoment-room-info-ban
  "u" #'neoment-room-info-unban
  "P" #'neoment-room-info-set-power-level
  "h" #'neoment-room-info-toggle-ignore
  "I" #'neoment-room-info-invite
  "E" #'neoment-room-info-set-name
  "T" #'neoment-room-info-set-topic
  "J" #'neoment-room-info-set-join-rule
  "H" #'neoment-room-info-set-history-visibility
  "G" #'neoment-room-info-toggle-guest-access
  "S" #'neoment-room-info-set-required-level
  "!" #'neoment-room-info-toggle-read-only
  "^" #'neoment-room-info-upgrade
  "n" #'neoment-set-room-display-name
  "M" #'neoment-set-room-avatar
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
  (add-hook 'text-scale-mode-hook #'neoment-room-info--text-scaled nil t)
  (visual-line-mode 1))

(defun neoment-room-info--text-scaled ()
  "Follow a `text-scale-mode' change of the current room info buffer.
When a graphic window shows it, schedule a re-render, so the status
bubbles' cap images are measured at the new size; repeated scale steps
cause one render."
  (let ((window (neoment-faces-measure-window)))
    (when (and window (display-graphic-p (window-frame window)))
      (neoment-ui-schedule (current-buffer) #'neoment-room-info--render-in-window))))

(defun neoment-room-info--show-avatar (file)
  "Display the avatar FILE under the title of the current buffer.
It is sized for the window that shows the buffer, in any frame."
  (let* ((window (neoment-faces-measure-window))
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

(defun neoment-room-info--goto-address (alias)
  "Move to the first line carrying the address ALIAS, when it is shown.
Return non-nil when found."
  (let ((pos (point-min))
        found)
    (while (and (not found) pos (< pos (point-max)))
      (if (equal (get-text-property pos 'neoment-address) alias)
          (setq found pos)
        (setq pos (next-single-property-change pos 'neoment-address))))
    (when found
      (goto-char found)
      (forward-line 0)
      t)))

(defun neoment-room-info--goto-permission (label)
  "Move to the line of the permission LABEL, when it is shown.
Return non-nil when found."
  (when-let* ((found (text-property-any (point-min) (point-max)
                                        'neoment-permission label)))
    (goto-char found)
    (forward-line 0)
    t))

(defun neoment-room-info--goto-address-in-section (alias label)
  "Move to the line of the address ALIAS under the line starting with LABEL.
The section is the lines after LABEL that carry an address, so the same
address shown in another section is not taken.  Return non-nil when
found."
  (let ((start (save-excursion
                 (goto-char (point-min))
                 (and (re-search-forward (concat "^" (regexp-quote label)) nil t)
                      (line-beginning-position 2))))
        found)
    (when start
      (save-excursion
        (goto-char start)
        (while (and (not found) (not (eobp))
                    (get-text-property (point) 'neoment-address))
          (if (equal (get-text-property (point) 'neoment-address) alias)
              (setq found (point))
            (forward-line 1)))))
    (when found
      (goto-char found)
      t)))

(defun neoment-room-info--line-address-section ()
  "Return the label of the address section of the current line, or nil.
It is the text before the colon of the nearest line above without an
address, such as \"Local addresses\"."
  (when (get-text-property (line-beginning-position) 'neoment-address)
    (save-excursion
      (forward-line 0)
      (while (and (not (bobp)) (get-text-property (point) 'neoment-address))
        (forward-line -1))
      (and (not (get-text-property (point) 'neoment-address))
           (looking-at "\\([^:\n]+\\):")
           (match-string-no-properties 1)))))

(defun neoment-room-info--goto-line-address (alias section)
  "Move to the line of the address ALIAS, in SECTION when it is shown there.
SECTION is a label of `neoment-room-info--line-address-section', or nil
to take the first line carrying ALIAS.  Return non-nil when found."
  (or (and section (neoment-room-info--goto-address-in-section alias section))
      (neoment-room-info--goto-address alias)))

(defun neoment-room-info-render-buffer ()
  "Re-render the current room information buffer.
Point stays on the line of the member, address or permission it was
on, when it is still listed, and otherwise on the same line number,
the avatar image line left out; see `neoment-room-info--logical-line'.
The bubbles and the width are measured in the window that shows the
buffer, in any frame.  When none does, the buffer is rendered again
once a window shows it."
  (let* ((window (neoment-faces-measure-window))
         (line (neoment-room-info--logical-line))
         (member (neoment-room-info--line-member))
         (address (neoment-room-info--line-address))
         (section (and address (neoment-room-info--line-address-section)))
         (permission (neoment-room-info--line-permission))
         (inhibit-read-only t)
         (neoment--bubble-edges (neoment-faces-buffer-bubble-edges)))
    (when (neoment-room-info--room neoment--room-id)
      (erase-buffer)
      (insert (neoment-room-info-render neoment--room-id
                                        :width (if window (window-width window) 50)
                                        :expanded neoment-room-info--members-expanded))
      (goto-char (point-min))
      (unless (or (and member (neoment-room-info--goto-member member))
                  (and address (neoment-room-info--goto-line-address address section))
                  (and permission (neoment-room-info--goto-permission permission)))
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
                        (neoment-room-info--show-avatar (plist-get result :ok))))))))
      (unless window
        (neoment-ui-schedule (current-buffer) #'neoment-room-info--render-in-window)))))

(defun neoment-room-info--render-in-window ()
  "Re-render the current room information buffer in its window.
Rendering in the window keeps its window point on the line.  When no
window shows the buffer, render it plainly."
  (if-let* ((window (neoment-faces-measure-window)))
      (with-selected-window window (neoment-room-info-render-buffer))
    (neoment-room-info-render-buffer)))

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
      (with-current-buffer buffer (neoment-room-info--render-in-window)))))

(defun neoment-room-info-schedule-refresh (&optional room-id)
  "Schedule a re-render of the room information buffer of ROOM-ID.
When ROOM-ID is nil, schedule every open room information buffer."
  (dolist (buffer (buffer-list))
    (when (and (eq (buffer-local-value 'major-mode buffer) 'neoment-room-info-mode)
               (or (null room-id)
                   (equal (buffer-local-value 'neoment--room-id buffer) room-id)))
      (neoment-ui-schedule buffer #'neoment-room-info--render-in-window))))

(defun neoment-room-info--ignored-users-changed (_old _new)
  "Re-render every open room information buffer.
Run when the ignored users change, so the ignored markers follow."
  (neoment-room-info-schedule-refresh))

(add-hook 'neoment-client-ignored-users-changed-functions
          #'neoment-room-info--ignored-users-changed)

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
        (neoment-moderation--fetch-guest-access room-id #'ignore))
      (unless (neoment-room-encryption room)
        (neoment-api-with-room-encryption
         room (lambda (encryption)
                (when encryption (neoment-room-info-refresh room-id)))))
      ;; Neither comes through sync, so both are fetched on every open;
      ;; the published addresses only when unknown.  Each fetch
      ;; re-renders this buffer once it records something; failures are
      ;; silent.
      (neoment-moderation-fetch-local-addresses room-id)
      (neoment-moderation-fetch-directory-visibility room-id)
      (unless (neoment-room-canonical-alias room)
        (neoment-moderation-fetch-canonical-alias room-id))
      ;; Re-renders this buffer once recorded.
      (unless (neoment-room-power-levels room)
        (neoment-moderation-fetch-power-levels room-id))
      ;; The version is not known for a room restored from an older
      ;; cache; the server's room versions, which mark the unstable
      ;; ones, are read once a session.  Failures are silent.
      (unless (neoment-room-room-version room)
        (neoment-moderation--fetch-room-version
         room-id (lambda () (neoment-room-info-refresh room-id))))
      (unless neoment-moderation--room-versions
        (neoment-moderation--read-room-versions
         (lambda (result)
           (unless (plist-get result :error)
             (neoment-room-info-schedule-refresh))))))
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
             (with-current-buffer buffer (neoment-room-info--render-in-window)))))))))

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

(defun neoment-room-info-toggle-ignore ()
  "Ignore the user on the current line, or unignore them when ignored.
Ignoring asks for a confirmation; unignoring does not.  Off a member
line, read a user to ignore with `completing-read'."
  (interactive)
  (let ((user (neoment-room-info--line-user)))
    (if (and user (neoment-user-ignored-p user))
        (neoment-moderation-unignore-user user)
      (neoment-moderation-ignore-user neoment--room-id user))))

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

(defun neoment-room-info-upgrade ()
  "Upgrade the room to another room version.
The version is read with `completing-read' and the upgrade confirmed;
the replacement room opens once the server created it."
  (interactive)
  (neoment-moderation-upgrade-room neoment--room-id))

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
  "Remove the address on the current line, or else the room avatar.
On an address line, a local address is removed and any other address
is unpublished.  Elsewhere the room avatar is removed, after confirming."
  (interactive)
  (if-let* ((alias (neoment-room-info--line-address)))
      (neoment-room-info--remove-or-unpublish neoment--room-id alias)
    (neoment-moderation-remove-avatar neoment--room-id)))

;;;; Permissions

(defun neoment-room-info--line-permission ()
  "Return the label of the permission on the current line, or nil."
  (get-text-property (line-beginning-position) 'neoment-permission))

(defun neoment-room-info-set-required-level ()
  "Change the level the permission on the current line requires.
Off a permission line, read the permission with `completing-read'."
  (interactive)
  (neoment-moderation-set-required-level neoment--room-id
                                         (neoment-room-info--line-permission)))

(defun neoment-room-info-toggle-read-only ()
  "Toggle whether only moderators can send messages in the room."
  (interactive)
  (neoment-moderation-toggle-read-only neoment--room-id))

;;;; Addresses

(defun neoment-room-info--line-address ()
  "Return the room address on the current line, or nil."
  (get-text-property (line-beginning-position) 'neoment-address))

(defun neoment-room-info--local-address-p (room-id alias)
  "Return non-nil when ALIAS is a known local address of ROOM-ID."
  (when-let* ((room (neoment-has-room room-id)))
    (let ((local (neoment-room-local-aliases room)))
      (and (listp local) (member alias local)))))

(defun neoment-room-info--remove-or-unpublish-known (room-id alias)
  "Remove ALIAS from ROOM-ID when it is a local address, else unpublish it.
The local addresses of ROOM-ID are known.  Both ask for confirmation."
  (if (neoment-room-info--local-address-p room-id alias)
      (neoment-moderation-remove-address room-id alias)
    (when (y-or-n-p (format "Unpublish the address %s? " alias))
      (neoment-moderation-unpublish-address room-id alias))))

(defun neoment-room-info--remove-or-unpublish (room-id alias)
  "Remove ALIAS from ROOM-ID when it is a local address, else unpublish it.
When the local addresses are unknown, they are fetched first, so that
the choice is made from what they are."
  (when-let* ((room (neoment-has-room room-id)))
    (if (listp (neoment-room-local-aliases room))
        (neoment-room-info--remove-or-unpublish-known room-id alias)
      (neoment-moderation-fetch-local-addresses
       room-id
       (lambda (result)
         (if-let* ((err (plist-get result :error)))
             (neoment-notify--error
              (format "Failed to fetch the addresses of %s: %s"
                      (neoment-moderation--room-name room-id)
                      (neoment-http-error-message err)))
           (neoment-moderation--prompt-later
            (lambda ()
              (neoment-room-info--remove-or-unpublish-known room-id alias)))))))))

(defun neoment-room-info-add-address ()
  "Add a local address to the room."
  (interactive)
  (neoment-moderation-add-address neoment--room-id))

(defun neoment-room-info-set-main-address ()
  "Change the main address of the room, read with `completing-read'."
  (interactive)
  (neoment-moderation-set-main-address neoment--room-id))

(defun neoment-room-info-set-alt-addresses ()
  "Change the alternative addresses of the room."
  (interactive)
  (neoment-moderation-set-alt-addresses neoment--room-id))

(defun neoment-room-info-toggle-directory ()
  "Publish the room in the room directory, or remove it from there."
  (interactive)
  (neoment-moderation-toggle-directory neoment--room-id))

(defun neoment-room-info--copy-address (alias)
  "Add ALIAS to the kill ring."
  (kill-new alias)
  (neoment-notify--message (format "Copied %s" alias)))

(defun neoment-room-info--address-actions (room alias)
  "Return the actions for the address ALIAS of the joined ROOM.
The result is an alist (LABEL . FUNCTION), each FUNCTION taking the
room id and ALIAS.  Only the actions that apply are offered."
  (let* ((canonical (neoment-room-canonical-alias room))
         (published (member alias (neoment-canonical-alias-list canonical)))
         (local (let ((l (neoment-room-local-aliases room)))
                  (and (listp l) (member alias l)))))
    (append
     (unless (equal alias (plist-get canonical :alias))
       (list (cons "Make main address" #'neoment-moderation-set-main-address)))
     (if published
         (list (cons "Unpublish" #'neoment-moderation-unpublish-address))
       (list (cons "Publish as alternative" #'neoment-moderation-publish-address)))
     (and local
          (list (cons "Remove address" #'neoment-moderation-remove-address)))
     (list (cons "Copy address"
                 (lambda (_room-id a) (neoment-room-info--copy-address a)))))))

(defun neoment-room-info-address-actions ()
  "Choose an action for the address on the current line and run it.
The actions are read with `completing-read'."
  (interactive)
  (let ((alias (neoment-room-info--line-address))
        (room (neoment-has-room neoment--room-id))
        (room-id neoment--room-id))
    (if (not (and alias room))
        (neoment-notify--message "No address on this line")
      (let* ((actions (neoment-room-info--address-actions room alias))
             (choice (completing-read (format "Action for %s: " alias)
                                      (mapcar #'car actions) nil t))
             (action (cdr (assoc choice actions))))
        (when action
          (funcall action room-id alias))))))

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
        (ban (cons "Ban" #'neoment-moderation-ban))
        (ignore (if (neoment-user-ignored-p user-id)
                    (cons "Unignore"
                          (lambda (_room-id user) (neoment-moderation-unignore-user user)))
                  (cons "Ignore" #'neoment-moderation-ignore-user)))
        (report (cons "Report" #'neoment-moderation-report-user)))
    (cond
     ((equal user-id (neoment-user-id)) (list level copy))
     ((equal membership "ban")
      (list (cons "Unban" #'neoment-moderation-unban) ignore report copy))
     ((equal membership "invite")
      (list dm (cons "Revoke invitation" #'neoment-moderation-kick) ban level
            ignore report copy))
     (t (list dm (cons "Kick" #'neoment-moderation-kick) ban level ignore report
              copy)))))

(defun neoment-room-info-member-actions ()
  "Choose an action for the member or address on the current line.
The actions offered depend on the member's membership; they are read
with `completing-read'.  On an address line, the address actions are
offered instead, see `neoment-room-info-address-actions'.  On a
permission line, that permission is changed, see
`neoment-room-info-set-required-level'."
  (interactive)
  (let ((member (neoment-room-info--line-member))
        (room-id neoment--room-id))
    (cond
     ((neoment-room-info--line-address)
      (neoment-room-info-address-actions))
     ((neoment-room-info--line-permission)
      (neoment-room-info-set-required-level))
     ((null member)
      (neoment-notify--message "No member on this line"))
     (t
      (let* ((user (car member))
             (actions (neoment-room-info--member-actions user (cdr member)))
             (choice (completing-read
                      (format "Action for %s: "
                              (neoment-moderation--member-label room-id user))
                      (mapcar #'car actions) nil t))
             (action (cdr (assoc choice actions))))
        (when action
          (funcall action room-id user)))))))

(defun neoment-room-info-quit ()
  "Kill the room information buffer and close its window.
A window created to show the buffer is deleted; a window that already
existed shows its previous buffer again."
  (interactive)
  (quit-window t))

(provide 'neoment-room-info)
;;; neoment-room-info.el ends here
