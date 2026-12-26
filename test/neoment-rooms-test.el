;;; neoment-rooms-test.el --- Tests for the room list  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 4 of the port: header lines, sections, room lines, previews,
;; the spaces tree, folding, the window, actions and pickers.

;;; Code:

(require 'test-helper)
(require 'neoment-rooms)
(require 'neoment-room-info)

(defvar neoment-rooms-test-now 1800000000.0
  "Fixed current time (seconds) for the tests.")

(defmacro neoment-rooms-test (&rest body)
  "Run BODY with a fresh synced client and no network."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment-rooms-test-now (float-time))
             (neoment--client nil)
             (neoment-sync--status-client nil)
             (neoment-rooms--fold-sections nil)
             (neoment-rooms--fold-spaces nil)
             (neoment-rooms--fold-loaded nil)
             (neoment-rooms-display-last-message 'message)
             (neoment-rooms-room-title-format 'room_space)
             (neoment-rooms-show-superseded-rooms nil)
             (neoment-icons neoment-default-icons)
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd))
         (neoment-test-new-client)
         (neoment-sync-status)
         (neoment-sync--set-status :kind 'stopped
                                   :last-sync (- (truncate neoment-rooms-test-now) 10))
         (neoment-test-with-http (lambda (_) 'pending)
           ,@body)))))

(defun neoment-rooms-test-room (id name &rest props)
  "Create the joined room ID named NAME with the user as member.
PROPS: :ago (minutes since activity), :fav, :direct, :low, :unread,
:notifications, :highlights, :message."
  (let ((room (neoment-get-room id)))
    (setf (neoment-room-name room) name)
    (puthash "@me:s" t (neoment-room-members room))
    (when (plist-member props :ago)
      (let ((ts (truncate (* 1000 (- neoment-rooms-test-now
                                     (* 60 (plist-get props :ago)))))))
        (setf (neoment-room-last-activity room) (list :timestamp ts :event-id (concat "$" id) :age 0)
              (neoment-room-unread-activity room) (list :timestamp ts :event-id (concat "$" id) :age 0))
        (setf (neoment-room-fully-read room)
              (if (plist-get props :unread) "$other" (concat "$" id)))))
    (setf (neoment-room-is-favorite room) (plist-get props :fav)
          (neoment-room-is-direct room) (plist-get props :direct)
          (neoment-room-is-lowpriority room) (plist-get props :low)
          (neoment-room-unread-notifications room) (or (plist-get props :notifications) 0)
          (neoment-room-unread-highlights room) (or (plist-get props :highlights) 0))
    (when (plist-get props :message)
      (puthash "$m" (neoment-message--create :id "$m" :sender "@alice:s"
                                             :content (plist-get props :message)
                                             :timestamp 1)
               (neoment-room-messages room)))
    room))

(defun neoment-rooms-test-render (&optional open-ids width)
  "Render the room list with OPEN-IDS and WIDTH."
  (neoment-rooms-render :width (or width 30) :open-ids open-ids
                        :now neoment-rooms-test-now))

(defun neoment-rooms-test-lines (&optional open-ids)
  "Return the rendered room list lines without properties."
  (split-string (substring-no-properties (neoment-rooms-test-render open-ids)) "\n"))

;;;; 4.1 Header

(ert-deftest neoment-rooms-title-line ()
  (should (equal (substring-no-properties (neoment-rooms--title-line 30))
                 (concat (make-string 10 ?─) " Neoment " (make-string 11 ?─))))
  (let ((line (neoment-rooms--title-line 30)))
    (should (eq (get-text-property 0 'face line) 'neoment-header-decoration))
    (should (eq (get-text-property 11 'face line) 'neoment-rooms-title))))

(ert-deftest neoment-rooms-empty-states ()
  (neoment-rooms-test
    (neoment-sync-reset)
    (should (equal (neoment-rooms-test-render) "No sync yet"))
    (neoment-sync--set-status :kind 'syncing)
    (should (equal (neoment-rooms-test-render) "Syncing..."))))

(ert-deftest neoment-rooms-user-line-variants ()
  (neoment-rooms-test
    (neoment-set-display-name "@me:s" "Douglas" 1)
    (neoment-set-presence "@me:s" '(:presence "online"))
    (let ((line (neoment-rooms--user-line neoment-rooms-test-now)))
      (should (equal (substring-no-properties line)
                     " Douglas │ ● online   ● synced"))
      (should (eq (get-text-property (string-search "● synced" line) 'face line)
                  'neoment-sync-ok))
      (should (eq (get-text-property (string-search "synced" line) 'face line)
                  'neoment-comment)))
    (neoment-set-presence "@me:s" '(:presence "unavailable"))
    (should (string-search "◐ unavailable"
                           (neoment-rooms--user-line neoment-rooms-test-now)))
    (neoment-set-presence "@me:s" nil)
    (should (string-search "○ offline" (neoment-rooms--user-line neoment-rooms-test-now)))
    (cl-flet ((status (ago &optional kind)
                (neoment-sync--set-status :kind (or kind 'stopped)
                                          :last-sync (and ago (- (truncate neoment-rooms-test-now) ago)))
                (let ((s (neoment-rooms--sync-status neoment-rooms-test-now)))
                  (concat (nth 0 s) " " (nth 1 s)))))
      (should (equal (status nil) "◇ offline"))
      (should (equal (status nil 'syncing) "◇ connecting"))
      (should (equal (status 30) "● synced"))
      (should (equal (status 600) "● 10m ago"))
      (should (equal (status 7200)
                     (concat "○ " (format-time-string "%H:%M" (- (truncate neoment-rooms-test-now) 7200))))))))

;;;; User line bubble caps (#288)

(defvar neoment-rooms-test-measured nil
  "Strings measured inside `neoment-rooms-test-with-caps', newest first.")

(defvar neoment-rooms-test-measured-faces nil
  "Faces the strings in `neoment-rooms-test-measured' were measured in.")

(defmacro neoment-rooms-test-with-caps (metrics &rest body)
  "Run BODY in a stubbed graphic frame with SVG, measuring rows as METRICS."
  (declare (indent 1))
  `(let ((neoment-rooms-test-measured nil)
         (neoment-rooms-test-measured-faces nil))
     (cl-letf (((symbol-function 'neoment-faces-row-metrics)
                (lambda (string &optional _window face)
                  (push (substring-no-properties string) neoment-rooms-test-measured)
                  (push face neoment-rooms-test-measured-faces)
                  ,metrics))
               ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
               ((symbol-function 'image-type-available-p)
                (lambda (type) (eq type 'svg)))
               ((symbol-function 'default-font-width) (lambda () 8)))
       ,@body)))

(defun neoment-rooms-test-cap-p (string pos)
  "Return non-nil when POS of STRING carries an SVG cap image 18 px tall."
  (let ((img (get-text-property pos 'display string)))
    (and (eq (car-safe img) 'image)
         (eq (image-property img :type) 'svg)
         (= (image-property img :height) 18))))

(ert-deftest neoment-rooms-user-line-bubble-caps ()
  (neoment-rooms-test
    (neoment-set-display-name "@me:s" "Douglas" 1)
    (neoment-set-presence "@me:s" '(:presence "online"))
    (let* ((content " Douglas │ ● online ")
           ;; The bubble is CONTENT and its two edge characters.
           (end (+ (length content) 2)))
      (neoment-rooms-test-with-caps '(14 . 4)
        (let ((line (neoment-rooms--user-line neoment-rooms-test-now)))
          ;; The content is measured with the sync status, in the content face.
          (should (equal neoment-rooms-test-measured
                         (list (concat content "  ● synced"))))
          (should (equal neoment-rooms-test-measured-faces '(neoment-bubble-content)))
          (should (neoment-rooms-test-cap-p line 0))
          (should (neoment-rooms-test-cap-p line (1- end)))
          (should-not (text-property-not-all 1 (1- end) 'display nil line))
          (should-not (text-property-not-all end (length line) 'display nil line))
          (should (equal (substring-no-properties line)
                         (concat (car neoment-faces-bubble-edges-nerd) content
                                 (cdr neoment-faces-bubble-edges-nerd) "  ● synced")))))
      ;; Without metrics (a terminal), no display property.
      (neoment-rooms-test-with-caps nil
        (let ((line (neoment-rooms--user-line neoment-rooms-test-now)))
          (should-not (text-property-not-all 0 (length line) 'display nil line)))))))

;;;; 4.2 Sections

(ert-deftest neoment-rooms-sections-and-priority ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!fav:s" "favdm" :fav t :direct t :ago 1)
    (neoment-rooms-test-room "!dm:s" "dm" :direct t :low t :ago 1)
    (neoment-rooms-test-room "!low:s" "low" :low t :ago 1)
    (neoment-rooms-test-room "!plain:s" "plain" :ago 1)
    (let* ((sections (neoment-rooms--classify '("!fav:s")))
           (ids (lambda (s) (mapcar #'neoment-room-id (alist-get s sections)))))
      (should (equal (funcall ids 'buffers) '("!fav:s")))
      (should (equal (funcall ids 'favorites) nil))
      (should (equal (funcall ids 'people) '("!dm:s")))
      (should (equal (funcall ids 'low_priority) '("!low:s")))
      (should (equal (funcall ids 'rooms) '("!plain:s"))))
    (let ((headers (seq-filter (lambda (l) (string-match-p "([0-9]+)\\'" l))
                               (neoment-rooms-test-lines))))
      ;; No Invited, Buffers or Spaces section.
      (should (equal (mapcar (lambda (l) (car (last (split-string l "  ")))) headers)
                     '("Favorites (1)" "People (1)" "Rooms (1)" "Low priority (1)"))))
    (neoment-get-invited-room "!inv:s")
    (should (member (concat "▼ " (neoment-icon 'invite) "  Invited (1)")
                    (neoment-rooms-test-lines)))))

(ert-deftest neoment-rooms-unread-before-recent ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "A" :ago 1)
    (neoment-rooms-test-room "!b:s" "B" :ago 60 :unread t)
    (should (equal (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil)))
                   '("!b:s" "!a:s")))))

(ert-deftest neoment-rooms-notifications-before-unread ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "A" :ago 1 :unread t)
    (neoment-rooms-test-room "!b:s" "B" :ago 60 :unread t :notifications 1)
    (should (equal (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil)))
                   '("!b:s" "!a:s")))))

(ert-deftest neoment-rooms-highlights-before-unread ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "A" :ago 1 :unread t)
    (neoment-rooms-test-room "!b:s" "B" :ago 60 :unread t :highlights 1)
    (should (equal (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil)))
                   '("!b:s" "!a:s")))))

(ert-deftest neoment-rooms-highlights-and-notifications-by-activity ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "A" :ago 60 :unread t :highlights 1)
    (neoment-rooms-test-room "!b:s" "B" :ago 1 :unread t :notifications 1)
    (should (equal (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil)))
                   '("!b:s" "!a:s")))))

(ert-deftest neoment-rooms-full-attention-order ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!read:s" "Read" :ago 1)
    (neoment-rooms-test-room "!unread:s" "Unread" :ago 5 :unread t)
    (neoment-rooms-test-room "!notif:s" "Notif" :ago 60 :unread t :notifications 2)
    (should (equal (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil)))
                   '("!notif:s" "!unread:s" "!read:s")))))

(ert-deftest neoment-rooms-counts-rank-first-even-when-read ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "A" :ago 1 :unread t)
    (neoment-rooms-test-room "!b:s" "B" :ago 60 :notifications 1)
    (should-not (neoment-room-unread-p (neoment-get-room "!b:s")))
    (should (equal (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil)))
                   '("!b:s" "!a:s")))))

(ert-deftest neoment-rooms-mark-read-clears-counts ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 60 :notifications 1 :highlights 1)
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-rooms-test-at "dev 1h"
        (neoment-rooms-toggle-read)))
    (let ((room (neoment-get-room "!r:s")))
      (should (equal (neoment-room-unread-highlights room) 0))
      (should (equal (neoment-room-unread-notifications room) 0))
      (should-not (neoment-rooms--has-counts room)))))

(ert-deftest neoment-rooms-mark-read-failure-keeps-counts ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 60 :notifications 1)
    (neoment-test-with-http (lambda (_) '(:error (:status 500)))
      (neoment-rooms-test-at "dev 1h"
        (neoment-rooms-toggle-read)))
    (should (neoment-rooms--has-counts (neoment-get-room "!r:s")))))

(ert-deftest neoment-rooms-header-face-and-blank-lines ()
  (neoment-rooms-test
    (let* ((text (neoment-rooms-test-render))
           (lines (split-string (substring-no-properties text) "\n"))
           (pos (string-search "Favorites" text)))
      (should (equal (nth 2 lines) ""))
      (should (equal (nth 3 lines) (concat "▼ " (neoment-icon 'favorite) "  Favorites (0)")))
      (should (equal (nth 4 lines) ""))
      (should (eq (get-text-property pos 'neoment-section text) 'favorites))
      (should (memq 'neoment-section-title
                    (ensure-list (get-text-property pos 'face text))))
      (should-not (get-text-property 0 'face (substring text (string-search "▼" text)))))))

;;;; 4.3 Room lines and previews

(ert-deftest neoment-rooms-room-line-format ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 5 :highlights 1 :notifications 1)
    (let* ((text (neoment-rooms-test-render))
           (line (seq-find (lambda (l) (string-search "dev" l))
                           (split-string text "\n"))))
      (should (equal (substring-no-properties line)
                     (concat "  " (neoment-icon 'room) "  dev 5m " (neoment-icon 'bell))))
      (should (memq 'neoment-notification-bell (ensure-list (get-text-property (1- (length line)) 'face line))))
      (should (memq 'neoment-room-icon-unread (ensure-list (get-text-property 2 'face line))))
      (should (memq 'neoment-room-unread (ensure-list (get-text-property 6 'face line))))
      (should (equal (get-text-property 0 'neoment-room line) "!r:s")))))

(ert-deftest neoment-rooms-relative-times-and-badges ()
  (let ((now (* 1000 (truncate neoment-rooms-test-now))))
    (should (equal (neoment-rooms--relative-time (- now 1000) now) "now"))
    (should (equal (neoment-rooms--relative-time (- now (* 5 60000)) now) "5m"))
    (should (equal (neoment-rooms--relative-time (- now (* 3 3600000)) now) "3h"))
    (should (equal (neoment-rooms--relative-time (- now (* 2 86400000)) now) "2d"))
    (let ((old (- now (* 10 86400000))))
      (should (equal (neoment-rooms--relative-time old now)
                     (format-time-string "%d/%m" (/ old 1000)))))
    (should (equal (neoment-rooms--relative-time
                    (* 1000 (truncate (float-time (encode-time '(0 0 12 13 11 2026 nil nil nil)))))
                    (* 1000 (truncate (float-time (encode-time '(0 0 12 23 11 2026 nil nil nil))))))
                   "13/11")))
  (neoment-rooms-test
    (let ((r (neoment-rooms-test-room "!r:s" "dev" :ago 1 :notifications 2)))
      (should (equal (neoment-rooms--badge r)
                     (cons (neoment-icon 'dot_circle) 'neoment-notification-circle)))
      (setf (neoment-room-unread-notifications r) 0
            (neoment-room-fully-read r) "$x")
      (should (equal (neoment-rooms--badge r) (cons "•" 'neoment-notification-dot)))
      (setf (neoment-room-last-activity r) nil)
      (should-not (neoment-rooms--badge r)))))

;;;; Issue #7: plain unread false positives

(defun neoment-rooms-test-order ()
  "Return the ids of the rooms group in display order."
  (mapcar #'neoment-room-id (alist-get 'rooms (neoment-rooms--classify nil))))

(defun neoment-rooms-test-now-ms ()
  "Return the test's current time in milliseconds."
  (truncate (* 1000 neoment-rooms-test-now)))

(ert-deftest neoment-rooms-receipt-moved-to-later-event-is-read ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "Old" :ago 60 :unread t)
    (neoment-rooms-test-room "!recent:s" "Recent" :ago 1)
    (let ((r (neoment-rooms-test-room "!a:s" "A" :ago 5 :unread t)))
      (should (equal (neoment-rooms--badge r) (cons "•" 'neoment-notification-dot)))
      (should (equal (neoment-rooms-test-order) '("!a:s" "!old:s" "!recent:s")))
      ;; Another client put the receipt on a later event this room never loaded.
      (setf (neoment-room-read-receipt r)
            (list :event-id "$later-state" :ts (neoment-rooms-test-now-ms)))
      (should-not (neoment-rooms--badge r))
      (should (equal (neoment-rooms-test-order) '("!old:s" "!recent:s" "!a:s"))))))

(ert-deftest neoment-rooms-own-message-is-read ()
  (neoment-rooms-test
    (let ((r (neoment-rooms-test-room "!a:s" "A" :ago 5)))
      (neoment-events-handle
       r (neoment-test-event "m.room.message" :id "$mine" :sender "@me:s"
                             :ts (neoment-rooms-test-now-ms)
                             :content '((msgtype . "m.text") (body . "hi"))))
      (should (equal (plist-get (neoment-room-last-activity r) :event-id) "$mine"))
      (should-not (neoment-room-unread-p r))
      (should-not (neoment-rooms--badge r)))))

(ert-deftest neoment-rooms-thread-reply-is-read-but-moves-up ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!b:s" "B" :ago 1)
    (let ((r (neoment-rooms-test-room "!a:s" "A" :ago 5)))
      (should (equal (neoment-rooms-test-order) '("!b:s" "!a:s")))
      (neoment-events-handle
       r (neoment-test-event "m.room.message" :id "$reply" :sender "@alice:s"
                             :ts (neoment-rooms-test-now-ms)
                             :content '((msgtype . "m.text") (body . "reply")
                                        (m.relates_to . ((rel_type . "m.thread")
                                                         (event_id . "$root"))))))
      (should-not (neoment-rooms--badge r))
      (should (equal (neoment-rooms-test-order) '("!a:s" "!b:s"))))))

(ert-deftest neoment-rooms-buffer-and-space-suffix ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "geral" :ago 1)
    (let ((space (neoment-rooms-test-room "!sp:s" "Neovim")))
      (neoment-room-add-space-child space "!r:s"))
    (let* ((text (neoment-rooms-test-render '("!r:s")))
           (line (seq-find (lambda (l) (string-search "geral" l)) (split-string text "\n"))))
      (should (string-suffix-p " Neovim" (substring-no-properties line)))
      (should (memq 'neoment-room-space (ensure-list (get-text-property (1- (length line)) 'face line))))
      (should (memq 'neoment-buffer-room (ensure-list (get-text-property 6 'face line))))
      (should (memq 'neoment-room-icon-buffer (ensure-list (get-text-property 2 'face line)))))
    (let ((neoment-rooms-room-title-format 'space_room))
      (should (seq-find (lambda (l) (string-search "Neovim/geral" l))
                        (neoment-rooms-test-lines '("!r:s")))))))

(ert-deftest neoment-rooms-previews ()
  (neoment-rooms-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "Alice Wonderland Long")
    (neoment-rooms-test-room "!r:s" "dev" :ago 1 :message (make-string 60 ?x))
    (let ((preview (cl-flet ((line () (nth 1 (member (concat "  " (neoment-icon 'room) "  dev 1m")
                                                     (neoment-rooms-test-lines)))))
                     (list (line)
                           (let ((neoment-rooms-display-last-message 'sender_message_inline)) (line))
                           (let ((neoment-rooms-display-last-message 'no)) (line))))))
      (should (equal (nth 0 preview) (concat "    │ " (make-string 39 ?x) "…")))
      (should (equal (nth 1 preview) (concat "    │ Alice Wonderla…: " (make-string 39 ?x) "…")))
      (should (equal (nth 2 preview) "")))
    (let ((neoment-rooms-display-last-message 'sender_message))
      (should (member "    │ Alice Wonderla…" (neoment-rooms-test-lines))))
    ;; Attachment without text.
    (let ((m (neoment-room-last-message (neoment-get-room "!r:s"))))
      (setf (neoment-message-content m) ""
            (neoment-message-attachment m) '(:type image :filename "cat.png")))
    (should (member (concat "    │ " (neoment-icon 'image) " cat.png") (neoment-rooms-test-lines)))
    ;; Preview lines are not rooms.
    (let* ((text (neoment-rooms-test-render))
           (pos (string-search "    │ " text)))
      (should (get-text-property pos 'neoment-preview text))
      (should-not (get-text-property pos 'neoment-room text)))))

;; The preview skips messages from ignored users (#311).
(ert-deftest neoment-rooms-preview-skips-ignored ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1 :message "from alice")))
      (puthash "$b" (neoment-message--create :id "$b" :sender "@bob:s"
                                             :content "from bob" :timestamp 2)
               (neoment-room-messages room))
      (should (string-search "from bob" (car (neoment-rooms--preview-lines room 0))))
      (neoment-client-set-ignored-users '("@bob:s"))
      (should (string-search "from alice" (car (neoment-rooms--preview-lines room 0))))
      ;; Other callers still get the newest message.
      (should (equal (neoment-message-id (neoment-room-last-message room)) "$b")))))

;; An attachment with no text and no file name is previewed by its kind (#274).
(ert-deftest neoment-rooms-preview-attachment-label ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1 :message "x")
    (let ((m (neoment-room-last-message (neoment-get-room "!r:s"))))
      (setf (neoment-message-content m) "")
      (cl-flet ((check (attachment sticker icon label)
                  (setf (neoment-message-attachment m) attachment
                        (neoment-message-is-sticker m) sticker)
                  (should (member (concat "    │ " (neoment-icon icon) " " label)
                                  (neoment-rooms-test-lines)))))
        (check '(:type image :mimetype "image/webp") t 'image "Sticker")
        (check '(:type image) nil 'image "Image")
        (check '(:type file) nil 'file "File")
        (check '(:type audio) nil 'audio "Audio")
        (check '(:type video) nil 'video "Video")
        (check '(:type location) nil 'location "Location")
        (check '(:mimetype "x/y") nil 'file "File")
        (check '(:type video :filename "") nil 'video "Video")
        (check '(:type image :filename "cat.png") nil 'image "cat.png")))))

;; A preview's sender is named as in its room (#35).
(ert-deftest neoment-rooms-preview-sender-room-name ()
  (neoment-rooms-test
    (let ((a (neoment-rooms-test-room "!a:s" "A" :ago 1 :message "x"))
          (b (neoment-rooms-test-room "!b:s" "B" :ago 2 :message "y"))
          (neoment-rooms-display-last-message 'sender_message))
      (neoment-test-set-member-name "!a:s" "@alice:s" "Alice A")
      (neoment-test-set-member-name "!b:s" "@alice:s" "Alice B" 5)
      (should (string-search "Alice A" (car (neoment-rooms--preview-lines a 0))))
      (should (string-search "Alice B" (car (neoment-rooms--preview-lines b 0)))))))

;;;; 4.4 Spaces and folding

(ert-deftest neoment-rooms-spaces-tree ()
  (neoment-rooms-test
    (let ((top (neoment-rooms-test-room "!top:s" "Top"))
          (sub (neoment-rooms-test-room "!sub:s" "Sub")))
      (neoment-rooms-test-room "!a:s" "a" :ago 1)
      (neoment-rooms-test-room "!b:s" "b" :ago 1)
      (neoment-get-room "!notmember:s")
      (neoment-room-add-space-child top "!a:s")
      (neoment-room-add-space-child top "!sub:s")
      (neoment-room-add-space-child top "!notmember:s")
      (neoment-room-add-space-child sub "!b:s")
      ;; Folded by default; Sub is not top level.
      (let ((lines (neoment-rooms-test-lines)))
        (should (member (concat "▼ " (neoment-icon 'space) "  Spaces (1)") lines))
        (should (member "  ▶ Top" lines))
        (should-not (member "  ▶ Sub" lines)))
      (setq neoment-rooms--fold-spaces '(("!top:s") ("!sub:s")))
      (let ((lines (neoment-rooms-test-lines)))
        (should (member "  ▼ Top" lines))
        (should (member (concat "    " (neoment-icon 'room) "  a 1m") lines))
        (should (member "    ▼ Sub" lines))
        (should (member (concat "      " (neoment-icon 'room) "  b 1m") lines))
        (should-not (seq-find (lambda (l) (string-search "notmember" l)) lines))))))

;;;; Superseded rooms (#302)

(defun neoment-rooms-test-upgrade (old new &optional join)
  "Tombstone room OLD with replacement NEW; with JOIN, the user joins NEW."
  (setf (neoment-room-tombstone (neoment-get-room old))
        (list :body "upgraded" :replacement-room new :sender "@admin:s"))
  (when join
    (puthash "@me:s" t (neoment-room-members (neoment-get-room new)))))

(defun neoment-rooms-test-shows (text)
  "Return non-nil when a rendered room list line contains TEXT."
  (seq-find (lambda (l) (string-search text l)) (neoment-rooms-test-lines)))

(defun neoment-rooms-test-header (name)
  "Return the rendered header line of section NAME, or nil."
  (seq-find (lambda (l) (string-match-p (concat name " ([0-9]+)\\'") l))
            (neoment-rooms-test-lines)))

(ert-deftest neoment-rooms-superseded-predicate ()
  (neoment-rooms-test
    (let ((old (neoment-rooms-test-room "!old:s" "old")))
      ;; No tombstone.
      (should-not (neoment-rooms--superseded-p old))
      ;; Tombstone without a replacement.
      (setf (neoment-room-tombstone old) (list :body "gone" :replacement-room nil))
      (should-not (neoment-rooms--superseded-p old))
      ;; Replacement unknown to the client.
      (setf (neoment-room-tombstone old) (list :body "up" :replacement-room "!new:s"))
      (should-not (neoment-rooms--superseded-p old))
      (should-not (neoment-has-room "!new:s"))
      ;; Replacement known but not joined.
      (neoment-get-room "!new:s")
      (should-not (neoment-rooms--superseded-p old))
      (should-not (neoment-rooms--hidden-p old))
      ;; Replacement joined.
      (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
      (should (neoment-rooms--superseded-p old))
      (should (neoment-rooms--hidden-p old))
      (let ((neoment-rooms-show-superseded-rooms t))
        (should (neoment-rooms--superseded-p old))
        (should-not (neoment-rooms--hidden-p old))))))

(ert-deftest neoment-rooms-superseded-self-replacement ()
  (neoment-rooms-test
    (let ((old (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)))
      ;; A tombstone naming the room itself does not supersede it.
      (setf (neoment-room-tombstone old)
            (list :body "up" :replacement-room "!old:s" :sender "@admin:s"))
      (should (neoment-room-is-member-p "!old:s"))
      (should-not (neoment-rooms--superseded-p old))
      (should-not (neoment-rooms--hidden-p old))
      (should (neoment-rooms-test-shows "oldroom")))))

(ert-deftest neoment-rooms-superseded-hidden-from-rooms ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (should-not (neoment-rooms-test-shows "oldroom"))
    (should (neoment-rooms-test-shows "newroom"))
    (should (string-suffix-p "Rooms (1)" (neoment-rooms-test-header "Rooms")))))

(ert-deftest neoment-rooms-superseded-replacement-not-joined ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (neoment-get-room "!new:s")
    (neoment-rooms-test-upgrade "!old:s" "!new:s")
    (should (neoment-rooms-test-shows "oldroom"))
    (should (string-suffix-p "Rooms (1)" (neoment-rooms-test-header "Rooms")))
    ;; A tombstone without a replacement keeps the room too.
    (setf (neoment-room-tombstone (neoment-get-room "!old:s")) (list :body "gone"))
    (should (neoment-rooms-test-shows "oldroom"))))

(ert-deftest neoment-rooms-superseded-joined-later ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (should (neoment-rooms-test-shows "oldroom"))
    ;; The tombstone arrives first; the replacement is not joined yet.
    (setf (neoment-room-tombstone (neoment-get-room "!old:s"))
          (list :body "up" :replacement-room "!new:s"))
    (should (neoment-rooms-test-shows "oldroom"))
    ;; A later sync reports the join of the replacement.
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (should-not (neoment-rooms-test-shows "oldroom"))
    (should (neoment-rooms-test-shows "newroom"))))

(ert-deftest neoment-rooms-superseded-replacement-left ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (should-not (neoment-rooms-test-shows "oldroom"))
    ;; The user leaves the replacement: the old room is listed again.
    (remhash "@me:s" (neoment-room-members (neoment-get-room "!new:s")))
    (should-not (neoment-room-is-member-p "!new:s"))
    (should (neoment-rooms-test-shows "oldroom"))
    (should-not (neoment-rooms-test-shows "newroom"))
    (should (string-suffix-p "Rooms (1)" (neoment-rooms-test-header "Rooms")))))

(ert-deftest neoment-rooms-superseded-favorite ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldfav" :ago 2 :fav t)
    (neoment-rooms-test-room "!other:s" "otherfav" :ago 3 :fav t)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (should-not (neoment-rooms-test-shows "oldfav"))
    (should (string-suffix-p "Favorites (1)" (neoment-rooms-test-header "Favorites")))
    (should-not (memq (neoment-get-room "!old:s")
                      (alist-get 'favorites (neoment-rooms--classify nil))))))

(ert-deftest neoment-rooms-superseded-open-in-buffers ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (should (equal (mapcar #'neoment-room-id
                           (alist-get 'buffers (neoment-rooms--classify '("!old:s"))))
                   '("!old:s")))
    (let ((lines (neoment-rooms-test-lines '("!old:s"))))
      (should (seq-find (lambda (l) (string-suffix-p "Buffers (1)" l)) lines))
      (should (seq-find (lambda (l) (string-search "oldroom" l)) lines)))))

(ert-deftest neoment-rooms-superseded-unread ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2 :unread t :highlights 3)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (let ((lines (neoment-rooms-test-lines)))
      (should-not (seq-find (lambda (l) (string-search "oldroom" l)) lines))
      ;; Highlights show the bell badge.
      (should-not (seq-find (lambda (l) (string-search (neoment-icon 'bell) l))
                            lines)))
    ;; Shown, the same room has its line and badge, so the checks above
    ;; are not vacuous.
    (let* ((neoment-rooms-show-superseded-rooms t)
           (line (seq-find (lambda (l) (string-search "oldroom" l))
                           (neoment-rooms-test-lines))))
      (should line)
      (should (string-search (neoment-icon 'bell) line)))))

(ert-deftest neoment-rooms-superseded-dm ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!olddm:s" "olddm" :ago 2 :direct t)
    (neoment-rooms-test-room "!newdm:s" "newdm" :ago 1 :direct t)
    (neoment-rooms-test-upgrade "!olddm:s" "!newdm:s" t)
    (should-not (neoment-rooms-test-shows "olddm"))
    (should (neoment-rooms-test-shows "newdm"))
    (should (string-suffix-p "People (1)" (neoment-rooms-test-header "People")))
    (should (equal (mapcar #'neoment-room-id
                           (alist-get 'people (neoment-rooms--classify nil)))
                   '("!newdm:s")))))

(ert-deftest neoment-rooms-superseded-top-level-space ()
  (neoment-rooms-test
    (let ((old (neoment-rooms-test-room "!oldsp:s" "OldSpace"))
          (new (neoment-rooms-test-room "!newsp:s" "NewSpace")))
      (setf (neoment-room-room-type old) "m.space"
            (neoment-room-room-type new) "m.space")
      (neoment-rooms-test-upgrade "!oldsp:s" "!newsp:s" t)
      (let ((lines (neoment-rooms-test-lines)))
        (should (member (concat "▼ " (neoment-icon 'space) "  Spaces (1)") lines))
        (should (member "  ▶ NewSpace" lines))
        (should-not (seq-find (lambda (l) (string-search "OldSpace" l)) lines)))
      (should (equal (mapcar #'neoment-room-id
                             (alist-get 'spaces (neoment-rooms--classify nil)))
                     '("!newsp:s"))))))

(ert-deftest neoment-rooms-superseded-space-child ()
  (neoment-rooms-test
    (let ((top (neoment-rooms-test-room "!top:s" "Top")))
      (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
      (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
      (neoment-room-add-space-child top "!old:s")
      (neoment-room-add-space-child top "!new:s")
      (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
      ;; Load the fold state before unfolding the space.
      (neoment-rooms-test-lines)
      (setq neoment-rooms--fold-spaces '(("!top:s")))
      (let ((lines (neoment-rooms-test-lines)))
        (should (member "  ▼ Top" lines))
        (should (member (concat "    " (neoment-icon 'room) "  newroom 1m") lines))
        (should-not (seq-find (lambda (l) (string-search "oldroom" l)) lines)))
      (let* ((neoment-rooms-show-superseded-rooms t)
             (lines (neoment-rooms-test-lines)))
        (should (member (concat "    " (neoment-icon 'room) "  newroom 1m") lines))
        (should (member (concat "    " (neoment-icon 'room) "  oldroom 2m") lines))))))

(ert-deftest neoment-rooms-toggle-superseded-key ()
  (should (eq (keymap-lookup neoment-rooms-mode-map "U")
              #'neoment-rooms-toggle-superseded)))

(ert-deftest neoment-rooms-toggle-superseded ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (with-current-buffer (neoment-rooms-test-buffer)
      (unwind-protect
          (progn
            (should-not (string-search "oldroom" (buffer-string)))
            (neoment-rooms-toggle-superseded)
            (should neoment-rooms-show-superseded-rooms)
            (should (equal (car (last neoment-test--messages))
                             "[Neoment] Superseded rooms shown"))
            (should (string-search "oldroom" (buffer-string)))
            (should (string-search "newroom" (buffer-string)))
            (neoment-rooms-test-goto "oldroom")
            (should (equal (neoment-rooms-test-line-room) "!old:s"))
            (let ((line (line-number-at-pos)))
              (neoment-rooms-toggle-superseded)
              (should-not neoment-rooms-show-superseded-rooms)
              (should (equal (car (last neoment-test--messages))
                             "[Neoment] Superseded rooms hidden"))
              (should-not (string-search "oldroom" (buffer-string)))
              (should (= (line-number-at-pos) line))))
        (kill-buffer)))))

(ert-deftest neoment-rooms-superseded-in-picker ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!old:s" "oldroom" :ago 2)
    (neoment-rooms-test-room "!new:s" "newroom" :ago 1)
    (neoment-rooms-test-upgrade "!old:s" "!new:s" t)
    (let (ids)
      (cl-letf (((symbol-function 'neoment-rooms-pick)
                 (lambda (room-ids &rest _) (setq ids room-ids))))
        (neoment-pick-room))
      (should (member "!old:s" ids))
      (should (member "!new:s" ids)))))

(ert-deftest neoment-rooms-space-child-removed-by-sync ()
  (neoment-rooms-test
    (let ((top (neoment-rooms-test-room "!top:s" "Top")))
      (neoment-rooms-test-room "!a:s" "a" :ago 1)
      (neoment-rooms-test-room "!b:s" "b" :ago 1)
      (neoment-room-add-space-child top "!a:s")
      (neoment-room-add-space-child top "!b:s")
      ;; The first render loads the fold state, so unfold after it.
      (neoment-rooms-test-lines)
      (setq neoment-rooms--fold-spaces '(("!top:s")))
      (should (member (concat "    " (neoment-icon 'room) "  a 1m")
                      (neoment-rooms-test-lines)))
      ;; Another client removes !a:s: the sync delivers empty content.
      (should (neoment-events-handle
               top (neoment-test-event "m.space.child" :state-key "!a:s" :content nil)))
      (let ((lines (neoment-rooms-test-lines)))
        (should (member "  ▼ Top" lines))
        (should-not (member (concat "    " (neoment-icon 'room) "  a 1m") lines))
        (should (member (concat "    " (neoment-icon 'room) "  b 1m") lines))))))

(ert-deftest neoment-rooms-empty-space-stays-space ()
  ;; A space whose last child was removed is still a space.
  (neoment-rooms-test
    (let ((top (neoment-rooms-test-room "!top:s" "Top")))
      (neoment-rooms-test-room "!a:s" "a" :ago 1)
      (setf (neoment-room-room-type top) "m.space")
      (neoment-room-add-space-child top "!a:s")
      (neoment-room-remove-space-child top "!a:s")
      (should (neoment-room-is-space "!top:s"))
      (let ((sections (neoment-rooms--classify nil)))
        (should (equal (mapcar #'neoment-room-id (alist-get 'spaces sections)) '("!top:s")))
        (should-not (member top (alist-get 'rooms sections))))
      (should (equal (neoment-rooms--room-icon top) (neoment-icon 'space)))
      (should (equal (neoment-rooms-picker-item "!top:s")
                     (cons (concat (neoment-icon 'space) "  Top") "!top:s")))
      (should (member "  ▶ Top" (neoment-rooms-test-lines))))
    ;; Without a type, a room is a space only while it has children.
    (let ((old (neoment-rooms-test-room "!old:s" "Old")))
      (neoment-room-add-space-child old "!x:s")
      (should (neoment-room-is-space "!old:s"))
      (neoment-room-remove-space-child old "!x:s")
      (should-not (neoment-room-is-space "!old:s")))))

(ert-deftest neoment-rooms-space-cycle-ends ()
  ;; Two spaces listing each other (set by another client) do not
  ;; recurse forever.
  (neoment-rooms-test
    (let ((top (neoment-rooms-test-room "!top:s" "Top"))
          (sub (neoment-rooms-test-room "!sub:s" "Sub")))
      (neoment-room-add-space-child top "!sub:s")
      (neoment-room-add-space-child sub "!top:s")
      (neoment-rooms-test-lines)
      (setq neoment-rooms--fold-spaces '(("!top:s") ("!sub:s")))
      (let ((lines (mapcar #'substring-no-properties
                           (neoment-rooms--space-lines top 1 0))))
        (should (equal lines '("  ▼ Top\n" "    ▼ Sub\n")))))))

(defun neoment-rooms-test-buffer ()
  "Render the room list into its buffer and return it."
  (let ((buffer (neoment-rooms--get-buffer)))
    (neoment-rooms-refresh)
    buffer))

(defun neoment-rooms-test-goto (text)
  "Move point to the line containing TEXT."
  (goto-char (point-min))
  (search-forward text)
  (forward-line 0))

(ert-deftest neoment-rooms-fold-toggling ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!dm:s" "Alice" :direct t :ago 1)
    (let ((sp (neoment-rooms-test-room "!sp:s" "Space")))
      (neoment-room-add-space-child sp "!dm:s"))
    (with-current-buffer (neoment-rooms-test-buffer)
      (unwind-protect
          (progn
            (neoment-rooms-test-goto "People (1)")
            (neoment-rooms-toggle-fold)
            (should (search-forward "▶" (line-end-position) t))
            (should-not (string-search "Alice 1m" (buffer-string)))
            ;; Space.
            (neoment-rooms-test-goto "▶ Space")
            (neoment-rooms-toggle-fold)
            (should (string-search "▼ Space" (buffer-string)))
            ;; Elsewhere.
            (goto-char (point-min))
            (neoment-rooms-toggle-fold)
            (should (neoment-test-message-p
                     "No section found on this line. Position the cursor over a section title."))
            ;; Reloaded from disk.
            (setq neoment-rooms--fold-sections nil neoment-rooms--fold-spaces nil
                  neoment-rooms--fold-loaded nil)
            (should (neoment-rooms--section-folded-p 'people))
            (should-not (neoment-rooms--space-folded-p "!sp:s")))
        (kill-buffer)))))

;;;; Point after re-render (#238)

(defmacro neoment-rooms-test-with-open (ids-var &rest body)
  "Run BODY with `neoment-rooms--open-room-ids' returning IDS-VAR's value."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'neoment-rooms--open-room-ids)
              (lambda () ,ids-var)))
     ,@body))

(ert-deftest neoment-rooms-section-at ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!o:s" "opened" :ago 1)
    (neoment-rooms-test-room "!r:s" "plain" :ago 2 :message "hello")
    (neoment-rooms-test-room "!c:s" "child" :ago 3)
    (let ((sp (neoment-rooms-test-room "!sp:s" "Space")))
      (neoment-room-add-space-child sp "!c:s"))
    ;; Load the fold state before unfolding the space.
    (neoment-rooms-test-lines)
    (neoment-rooms-test-lines)            ; loads the fold state
    (setq neoment-rooms--fold-spaces '(("!sp:s")))
    (let ((open '("!o:s")))
      (neoment-rooms-test-with-open open
        (with-current-buffer (neoment-rooms-test-buffer)
          (unwind-protect
              (progn
                (should-not (neoment-rooms--section-at (point-min)))
                (neoment-rooms-test-goto "Buffers (1)")
                (should (eq (neoment-rooms--section-at (point)) 'buffers))
                (neoment-rooms-test-goto "opened 1m")
                (should (eq (neoment-rooms--section-at (point)) 'buffers))
                (neoment-rooms-test-goto "plain 2m")
                (should (eq (neoment-rooms--section-at (point)) 'rooms))
                ;; Preview line of plain.
                (forward-line 1)
                (should (get-text-property (point) 'neoment-preview))
                (should (eq (neoment-rooms--section-at (point)) 'rooms))
                ;; Room inside the space subtree.
                (neoment-rooms-test-goto (concat "    " (neoment-icon 'room) "  child"))
                (should (eq (neoment-rooms--section-at (point)) 'spaces))
                (should (eq (neoment-rooms--section-at (line-end-position)) 'spaces)))
            (kill-buffer)))))))

(defun neoment-rooms-test-many-rooms (n)
  "Create N plain rooms with recent activity."
  (dotimes (i n)
    (neoment-rooms-test-room (format "!p%02d:s" i) (format "plain%02d" i) :ago (1+ i))))

(defun neoment-rooms-test-line-room ()
  "Return the room id on the line at point."
  (get-text-property (line-beginning-position) 'neoment-room))

(ert-deftest neoment-rooms-close-far-room-keeps-point ()
  (neoment-rooms-test
    (neoment-rooms-test-many-rooms 30)
    (neoment-rooms-test-room "!z:s" "zulu" :ago 100 :low t)
    (let ((open '("!z:s")))
      (neoment-rooms-test-with-open open
        (with-current-buffer (neoment-rooms-test-buffer)
          (unwind-protect
              (progn
                (neoment-rooms-test-goto "zulu")
                (should (eq (neoment-rooms--section-at (point)) 'buffers))
                (forward-char 3)
                (let ((line (line-number-at-pos))
                      (column (current-column)))
                  (setq open nil)
                  (neoment-rooms-refresh)
                  (should (= (line-number-at-pos) line))
                  ;; Same column, or the end of a shorter line.
                  (should (= (current-column)
                             (min column (- (line-end-position) (line-beginning-position)))))
                  (should-not (equal (neoment-rooms-test-line-room) "!z:s"))))
            (kill-buffer)))))))

(ert-deftest neoment-rooms-close-far-room-keeps-window-start ()
  (neoment-rooms-test
    (neoment-rooms-test-many-rooms 30)
    (neoment-rooms-test-room "!z:s" "zulu" :ago 100 :low t)
    (let ((open '("!z:s")))
      (neoment-rooms-test-with-open open
        (delete-other-windows)
        (let ((window (neoment-rooms--show)))
          (unwind-protect
              (progn
                (skip-unless (and window (window-live-p window)))
                (with-current-buffer (neoment-rooms--buffer)
                  (neoment-rooms-test-goto "zulu")
                  (set-window-point window (point))
                  (set-window-start window (point-min))
                  (let ((line (line-number-at-pos))
                        (start-line (line-number-at-pos (window-start window))))
                    (setq open nil)
                    (neoment-rooms-refresh)
                    (should (= (line-number-at-pos (window-point window)) line))
                    ;; Batch mode has no redisplay, so window start
                    ;; never moves on its own and this check alone
                    ;; cannot fail.  Also check that window point is
                    ;; inside the visible window, which fails when
                    ;; point jumps to the room's new far position.
                    (should (= (line-number-at-pos (window-start window)) start-line))
                    (should (< (line-number-at-pos (window-point window))
                               (+ start-line (window-body-height window)))))))
            (when (window-live-p window) (delete-window window))
            (kill-buffer (neoment-rooms--buffer))))))))

(ert-deftest neoment-rooms-close-with-other-open-keeps-point ()
  (neoment-rooms-test
    (neoment-rooms-test-many-rooms 10)
    (neoment-rooms-test-room "!a:s" "alpha" :ago 1)
    (neoment-rooms-test-room "!z:s" "zulu" :ago 100 :low t)
    (let ((open '("!a:s" "!z:s")))
      (neoment-rooms-test-with-open open
        (with-current-buffer (neoment-rooms-test-buffer)
          (unwind-protect
              (progn
                (neoment-rooms-test-goto "zulu")
                (should (eq (neoment-rooms--section-at (point)) 'buffers))
                (let ((line (line-number-at-pos)))
                  (setq open '("!a:s"))
                  (neoment-rooms-refresh)
                  (should (= (line-number-at-pos) line))
                  (should-not (equal (neoment-rooms-test-line-room) "!z:s"))
                  (should-not (eq (neoment-rooms--section-at (point)) 'low_priority))))
            (kill-buffer)))))))

(ert-deftest neoment-rooms-close-space-child-keeps-point ()
  ;; A closed room that is also in an unfolded space is not followed
  ;; into the Spaces section.
  (neoment-rooms-test
    (neoment-rooms-test-many-rooms 30)
    (neoment-rooms-test-room "!c:s" "child" :ago 100)
    (let ((sp (neoment-rooms-test-room "!sp:s" "Space")))
      (neoment-room-add-space-child sp "!c:s"))
    ;; Load the fold state before unfolding the space.
    (neoment-rooms-test-lines)
    (neoment-rooms-test-lines)            ; loads the fold state
    (setq neoment-rooms--fold-spaces '(("!sp:s")))
    (let ((open '("!c:s")))
      (neoment-rooms-test-with-open open
        (with-current-buffer (neoment-rooms-test-buffer)
          (unwind-protect
              (progn
                (neoment-rooms-test-goto "child")
                (should (eq (neoment-rooms--section-at (point)) 'buffers))
                (let ((line (line-number-at-pos)))
                  (setq open nil)
                  (neoment-rooms-refresh)
                  (should (= (line-number-at-pos) line))
                  (should-not (equal (neoment-rooms-test-line-room) "!c:s"))
                  (should-not (eq (neoment-rooms--section-at (point)) 'spaces))))
            (kill-buffer)))))))

(ert-deftest neoment-rooms-refresh-follows-room-on-resort ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "alpha" :ago 1)
    (neoment-rooms-test-room "!b:s" "bravo" :ago 2)
    (neoment-rooms-test-room "!c:s" "charlie" :ago 3)
    (let ((open nil))
      (neoment-rooms-test-with-open open
        (with-current-buffer (neoment-rooms-test-buffer)
          (unwind-protect
              (progn
                (neoment-rooms-test-goto "bravo")
                (let ((line (line-number-at-pos)))
                  ;; charlie gets newer activity and moves above bravo.
                  (neoment-rooms-test-room "!c:s" "charlie" :ago 0)
                  (neoment-rooms-refresh)
                  (should (equal (neoment-rooms-test-line-room) "!b:s"))
                  (should (/= (line-number-at-pos) line))))
            (kill-buffer)))))))

(ert-deftest neoment-rooms-refresh-follows-room-into-buffers ()
  (neoment-rooms-test
    (neoment-rooms-test-many-rooms 10)
    (neoment-rooms-test-room "!b:s" "bravo" :ago 50)
    (let ((open nil))
      (neoment-rooms-test-with-open open
        (with-current-buffer (neoment-rooms-test-buffer)
          (unwind-protect
              (progn
                (neoment-rooms-test-goto "bravo")
                (should (eq (neoment-rooms--section-at (point)) 'rooms))
                (setq open '("!b:s"))
                (neoment-rooms-refresh)
                (should (equal (neoment-rooms-test-line-room) "!b:s"))
                (should (eq (neoment-rooms--section-at (point)) 'buffers)))
            (kill-buffer)))))))

;;;; Point on an open room shown in Spaces (#240)

(defmacro neoment-rooms-test-space-child (open-ids &rest body)
  "Run BODY in the room list with room \"child\" under an unfolded space.
OPEN-IDS is the initial list of open room ids.  BODY can change
which rooms are open by setting the variable `open'."
  (declare (indent 1))
  `(neoment-rooms-test
     (neoment-rooms-test-many-rooms 10)
     (neoment-rooms-test-room "!c:s" "child" :ago 100)
     (let ((sp (neoment-rooms-test-room "!sp:s" "Space")))
       (neoment-room-add-space-child sp "!c:s"))
     ;; Load the fold state before unfolding the space.
     (neoment-rooms-test-lines)
     (neoment-rooms-test-lines)            ; loads the fold state
    (setq neoment-rooms--fold-spaces '(("!sp:s")))
     (let ((open ,open-ids))
       (neoment-rooms-test-with-open open
         (with-current-buffer (neoment-rooms-test-buffer)
           (unwind-protect
               (progn ,@body)
             (kill-buffer)))))))

(defmacro neoment-rooms-test-open-space-child (&rest body)
  "Run BODY in the room list with open room \"child\" under an unfolded space."
  (declare (indent 0))
  `(neoment-rooms-test-space-child (list "!c:s") ,@body))

(defun neoment-rooms-test-goto-space-child ()
  "Move point to the line of \"child\" under its space."
  (neoment-rooms-test-goto (concat "    " (neoment-icon 'room) "  child")))

(ert-deftest neoment-rooms-refresh-keeps-open-room-in-spaces ()
  (neoment-rooms-test-open-space-child
    (neoment-rooms-test-goto-space-child)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'spaces))
    (neoment-rooms-refresh)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'spaces))))

(ert-deftest neoment-rooms-refresh-keeps-open-room-in-buffers ()
  (neoment-rooms-test-open-space-child
    (neoment-rooms-test-goto "child")
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'buffers))
    (neoment-rooms-refresh)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'buffers))))

;; A space child that is not open is listed under its space and in
;; Rooms.  Point on its Rooms line used to jump up to the Spaces line.
(ert-deftest neoment-rooms-refresh-keeps-space-child-in-rooms ()
  (neoment-rooms-test-space-child nil
    (neoment-rooms-test-goto "child 1h Space")
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'rooms))
    (neoment-rooms-refresh)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'rooms))))

(ert-deftest neoment-rooms-refresh-follows-space-child-into-buffers ()
  (neoment-rooms-test-space-child nil
    (neoment-rooms-test-goto "child 1h Space")
    (should (eq (neoment-rooms--section-at (point)) 'rooms))
    (setq open (list "!c:s"))
    (neoment-rooms-refresh)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'buffers))))

(ert-deftest neoment-rooms-refresh-keeps-space-child-in-spaces-when-opened ()
  (neoment-rooms-test-space-child nil
    (neoment-rooms-test-goto-space-child)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'spaces))
    (setq open (list "!c:s"))
    (neoment-rooms-refresh)
    (should (equal (neoment-rooms-test-line-room) "!c:s"))
    (should (eq (neoment-rooms--section-at (point)) 'spaces))))

;;;; 4.5 Window

(ert-deftest neoment-rooms-toggle-window ()
  (neoment-rooms-test
    (delete-other-windows)
    (neoment-toggle-rooms-list)
    (let ((window (neoment-rooms--window)))
      (should window)
      (should (window-parameter window 'window-side))
      (should (window-dedicated-p window))
      (should (eq (window-buffer (selected-window)) (neoment-rooms--buffer)))
      (with-current-buffer (neoment-rooms--buffer)
        (should (eq major-mode 'neoment-rooms-mode))
        (should (eq window-size-fixed 'width))
        (should hl-line-mode)))
    (neoment-toggle-rooms-list)
    (should-not (neoment-rooms--window))
    (kill-buffer (neoment-rooms--buffer))))

(ert-deftest neoment-rooms-width ()
  (cl-letf (((symbol-function 'frame-width) (lambda (&rest _) 300)))
    (should (= (neoment-rooms--default-width) 50)))
  (cl-letf (((symbol-function 'frame-width) (lambda (&rest _) 120)))
    (should (= (neoment-rooms--default-width) 24))))

;;;; 4.6 Actions

(defmacro neoment-rooms-test-at (text &rest body)
  "Run BODY in the rendered room list with point on the line with TEXT."
  (declare (indent 1))
  `(with-current-buffer (neoment-rooms-test-buffer)
     (unwind-protect
         (progn (neoment-rooms-test-goto ,text) ,@body)
       (kill-buffer))))

(ert-deftest neoment-rooms-tag-actions ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-favorite)
        (let ((req (car neoment-test--requests)))
          (should (eq (plist-get req :method) 'put))
          (should (equal (plist-get req :url)
                         "https://hs.example/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/tags/m.favourite"))
          (should (equal (plist-get req :json) '((order . 0)))))
        (should (neoment-test-message-p "dev added to favorites"))
        (should (neoment-room-is-favorite (neoment-get-room "!r:s")))
        (neoment-rooms-test-goto "dev 1m")
        (neoment-rooms-toggle-favorite)
        (should (eq (plist-get (cadr neoment-test--requests) :method) 'delete))
        (should (neoment-test-message-p "dev removed from favorites"))))
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "boom")))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-low-priority)
        (should (neoment-test-message-p "Error adding dev to low priority: boom"))))))

(ert-deftest neoment-rooms-invite-specific-messages ()
  (neoment-rooms-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "invroom")
    (neoment-rooms-test-at "invroom"
      (neoment-rooms-toggle-favorite)
      (should (neoment-test-message-p "You cannot add an invited room to favorites."))
      (neoment-rooms-room-notification-settings)
      (should (neoment-test-message-p
               "Notification settings are available after joining the room."))
      (neoment-rooms-toggle-direct)
      (should (neoment-test-message-p "You cannot mark an invited room as direct.")))))

(ert-deftest neoment-rooms-invite-reject ()
  (neoment-rooms-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "invroom")
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (prompt &rest _)
                   (should (equal prompt "You have been invited to join the room: invroom"))
                   '(?r "Reject"))))
        (neoment-rooms-test-at "invroom"
          (neoment-rooms-enter)))
      (should (equal (car (neoment-test-request-urls))
                     "https://hs.example/_matrix/client/v3/rooms/%21i%3As/leave"))
      (should (neoment-test-message-p "Left room: invroom"))
      (should-not (neoment-has-invited-room "!i:s")))))

(defun neoment-rooms-test-answer-invite (key)
  "Answer the invite to !i:s with KEY.
Return (PATHS CHOICES): the room actions requested and the names of
the choices offered."
  (let (offered)
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "invroom")
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (_prompt choices &rest _)
                   (setq offered choices)
                   (assq key choices))))
        (neoment-rooms--handle-invite "!i:s"))
      (list (mapcar (lambda (url) (string-remove-prefix
                                   "https://hs.example/_matrix/client/v3/rooms/" url))
                    (neoment-test-request-urls))
            offered))))

(ert-deftest neoment-rooms-invite-forget ()
  ;; (OPTION KEY FORGOTTEN)
  (pcase-dolist (`(,option ,key ,forgotten)
                 '((ask ?r nil) (ask ?f t) (t ?r t) (nil ?r nil)))
    (neoment-rooms-test
      (let ((neoment-forget-on-leave option))
        (pcase-let ((`(,paths ,choices) (neoment-rooms-test-answer-invite key)))
          (should (equal paths (if forgotten '("%21i%3As/leave" "%21i%3As/forget")
                                 '("%21i%3As/leave"))))
          (should (equal choices
                         (if (eq option 'ask)
                             '((?j "Join") (?r "Reject") (?f "Reject and forget")
                               (?c "Cancel"))
                           '((?j "Join") (?r "Reject") (?c "Cancel"))))))
        (should (equal neoment-test--messages
                       (if forgotten '("[Neoment] Left and forgot room invroom")
                         '("[Neoment] Left room: invroom"))))
        (should-not (neoment-has-invited-room "!i:s"))))))

(ert-deftest neoment-rooms-invite-forget-leave-fails ()
  (neoment-rooms-test
    (neoment-get-invited-room "!i:s")
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "boom")))
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (&rest _) '(?f "Reject and forget"))))
        (neoment-rooms--handle-invite "!i:s"))
      (should (= (length neoment-test--requests) 1))
      (should (neoment-test-message-p "Error leaving room: boom")))))

(ert-deftest neoment-rooms-invite-join-minibuffer-busy ()
  (neoment-rooms-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "invroom")
    (save-window-excursion
      (let ((window (selected-window))
            opened joined)
        (neoment-test-with-http (lambda (_) '(:ok ((room_id . "!i:s"))))
          (cl-letf (((symbol-function 'read-multiple-choice)
                     (lambda (&rest _) '(?j "Join")))
                    ((symbol-function 'neoment-space-open) (lambda (id) (push id opened)))
                    ((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                    ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
            (neoment-rooms--handle-invite "!i:s" nil (lambda (id) (push id joined))))
          (should (string-suffix-p "/join/%21i%3As" (car (neoment-test-request-urls)))))
        (should (equal joined '("!i:s")))
        (should-not opened)
        (should (eq (selected-window) window))
        (should (neoment-test-message-p
                 "invroom not opened: minibuffer is busy; open it from the room list"))))))

(defconst neoment-rooms-test-marked-unread-url
  "https://hs.example/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread"
  "The marked unread account data URL of @me:s in !r:s.")

(ert-deftest neoment-api-set-room-account-data-request ()
  (neoment-rooms-test
    (let (results)
      (neoment-test-with-http
          (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN")))
        (neoment-api-set-room-account-data
         "!r:s" "m.marked_unread" '((unread . t))
         (lambda (result) (push result results)))
        (let ((req (car neoment-test--requests)))
          (should (eq (plist-get req :method) 'put))
          (should (equal (plist-get req :url) neoment-rooms-test-marked-unread-url))
          (should (equal (plist-get req :json) '((unread . t))))))
      (should (equal results '((:error (:status 403 :errcode "M_FORBIDDEN"))))))))

(ert-deftest neoment-rooms-mark-unread-fails ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (neoment-test-with-http
        (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN")))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-read)))
    (should (neoment-test-message-p
             "Failed to mark room 'dev' as unread: M_FORBIDDEN"))
    (should-not (neoment-test-message-p "Room 'dev' marked as unread"))
    (should-not (neoment-room-unread (neoment-get-room "!r:s")))
    (should-not (neoment-room-unread-p (neoment-get-room "!r:s")))))

(ert-deftest neoment-rooms-mark-read-clears-marked-unread ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (setf (neoment-room-unread (neoment-get-room "!r:s")) t)
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-read))
      (should (seq-find (lambda (r) (string-suffix-p "/read_markers" (plist-get r :url)))
                        neoment-test--requests))
      (let ((req (seq-find (lambda (r) (equal (plist-get r :url)
                                              neoment-rooms-test-marked-unread-url))
                           neoment-test--requests)))
        (should req)
        (should (eq (plist-get req :method) 'put))
        (should (equal (plist-get req :json) '((unread . :false))))))
    (should (neoment-test-message-p "Room 'dev' marked as read"))
    (should-not (neoment-room-unread (neoment-get-room "!r:s")))))

(ert-deftest neoment-rooms-mark-read-clears-read-hold ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      ;; Marking unread keeps the hold set with `m' in the room buffer.
      (puthash "main" '(1000 . "$2") (neoment-room-read-holds room))
      (puthash "$root" '(1000 . "$r2") (neoment-room-read-holds room))
      (neoment-test-with-http (lambda (_) '(:ok nil))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-toggle-read)))
      (should (neoment-room-unread room))
      (should (equal (gethash "main" (neoment-room-read-holds room)) '(1000 . "$2")))
      ;; Marking read clears it; thread holds are left alone.
      (neoment-test-with-http (lambda (_) '(:ok nil))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-toggle-read)))
      (should-not (neoment-room-unread room))
      (should-not (gethash "main" (neoment-room-read-holds room)))
      (should (equal (gethash "$root" (neoment-room-read-holds room)) '(1000 . "$r2"))))))

(ert-deftest neoment-rooms-mark-read-clear-flag-fails ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (setf (neoment-room-unread (neoment-get-room "!r:s")) t)
    (neoment-test-with-http
        (lambda (req)
          (if (string-search "/account_data/" (plist-get req :url))
              '(:error (:status 403 :errcode "M_FORBIDDEN"))
            '(:ok nil)))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-read)))
    (should (neoment-test-message-p
             "Failed to mark room 'dev' as read: M_FORBIDDEN"))))

(ert-deftest neoment-rooms-mark-read-clears-flag-without-event-id ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-unread room) t
            (neoment-room-last-activity room)
            (plist-put (neoment-room-last-activity room) :event-id nil)))
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-read))
      (should (equal (neoment-test-request-urls)
                     (list neoment-rooms-test-marked-unread-url)))
      (should (equal (plist-get (car neoment-test--requests) :json)
                     '((unread . :false)))))
    (should (neoment-test-message-p "Room 'dev' marked as read"))
    (should-not (neoment-test-message-p
                 "No activity found in this room to mark as read."))
    (should-not (neoment-room-unread (neoment-get-room "!r:s")))))

(ert-deftest neoment-rooms-mark-read-counts-only ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1 :notifications 1)
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-read))
      (should (seq-find (lambda (u) (string-suffix-p "/read_markers" u))
                        (neoment-test-request-urls)))
      (should-not (seq-find (lambda (u) (string-search "/account_data/" u))
                            (neoment-test-request-urls))))))

(ert-deftest neoment-rooms-direct-read-status ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (neoment-test-with-http (lambda (_) '(:ok ((event_id . "$e"))))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-toggle-direct)
        (should (neoment-test-message-p "dev marked as direct"))
        (should (null neoment-test--requests))
        ;; Read room -> marked unread.
        (neoment-rooms-test-goto "dev 1m")
        (neoment-rooms-toggle-read)
        (let ((req (car neoment-test--requests)))
          (should (eq (plist-get req :method) 'put))
          (should (equal (plist-get req :url) neoment-rooms-test-marked-unread-url))
          (should (equal (plist-get req :json) '((unread . t)))))
        (should-not (seq-find (lambda (u) (string-search "/send/" u))
                              (neoment-test-request-urls)))
        (should (neoment-test-message-p "Room 'dev' marked as unread"))
        ;; Unread room -> marked unread flag cleared and private receipt.
        (neoment-rooms-test-goto "dev 1m")
        (neoment-rooms-toggle-read)
        (let ((req (nth 1 neoment-test--requests)))
          (should (eq (plist-get req :method) 'put))
          (should (equal (plist-get req :url) neoment-rooms-test-marked-unread-url))
          (should (equal (plist-get req :json) '((unread . :false)))))
        (let ((req (nth 2 neoment-test--requests)))
          (should (string-suffix-p "/read_markers" (plist-get req :url)))
          (should (equal (plist-get req :json) '((m.read.private . "$!r:s")))))
        (should (neoment-test-message-p "Room 'dev' marked as read"))))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (prompt &rest _)
                 (should (equal prompt "Change status (current: offline): "))
                 "◐ unavailable")))
      (neoment-rooms-change-status))
    (should (equal (neoment-client-desired-presence neoment--client) "unavailable"))
    (should (neoment-test-message-p "Status will change to 'unavailable' on next sync"))))

(ert-deftest neoment-rooms-refresh-state ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (neoment-test-with-http
        (lambda (_) '(:ok (((type . "m.room.name") (event_id . "$n") (content . ((name . "dev")))))))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-refresh-room-state)))
    (should (neoment-test-message-p "Refreshing state for dev..."))
    (should (neoment-test-message-p "No new state for dev"))
    (neoment-test-with-http
        (lambda (_) '(:ok (((type . "m.room.topic") (event_id . "$t") (content . ((topic . "new"))))
                           ((type . "m.room.message") (event_id . "$x") (content . ((body . "ignored")))))))
      (neoment-rooms-test-at "dev 1m"
        (neoment-rooms-refresh-room-state)))
    (should (neoment-test-message-p "State updated for dev"))
    (should (equal (neoment-room-topic (neoment-get-room "!r:s")) "new"))
    (should-not (neoment-room-last-message (neoment-get-room "!r:s")))))

;; Issue #317: a state refresh teaches the room's encryption.
(ert-deftest neoment-rooms-refresh-state-without-encryption ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1))
          (create (neoment-test-event "m.room.create" :state-key ""
                                      :content '((room_version . "10")))))
      (should-not (neoment-room-encryption room))
      ;; Known already, so that only the encryption is learned.
      (neoment-events-handle room create)
      (neoment-test-with-http
          (lambda (_) `(:ok (,create
                             ((type . "m.room.name") (event_id . "$n") (state_key . "")
                              (content . ((name . "dev")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (eq (neoment-room-encryption room) 'unencrypted))
      (should (neoment-test-message-p "No new state for dev")))))

;; Issue #352: a state without `m.room.create' is not full, so it does not
;; show that the room is unencrypted.
(ert-deftest neoment-rooms-refresh-state-incomplete-leaves-encryption-unknown ()
  (dolist (state '(nil
                   ("oops")
                   (((type . "m.room.name") (event_id . "$n") (state_key . "")
                     (content . ((name . "dev")))))
                   (((type . "m.room.create") (event_id . "$c") (sender . "@a:s")
                     (state_key . "x") (content . ((room_version . "10")))))))
    (neoment-rooms-test
      (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1))
            (debug-on-error nil))
        (neoment-test-with-http (lambda (_) (list :ok state))
          (neoment-rooms-test-at "dev 1m"
            (neoment-rooms-refresh-room-state)))
        (should-not (neoment-room-encryption room))))))

(ert-deftest neoment-rooms-refresh-state-with-encryption ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-encryption room) 'unencrypted)
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.encryption") (event_id . "$e")
                              (sender . "@a:s") (state_key . "")
                              (content . ((algorithm . "m.megolm.v1.aes-sha2")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (eq (neoment-room-encryption room) 'encrypted))
      (should (neoment-test-message-p "State updated for dev"))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-rooms-refresh-state-never-downgrades-encryption ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-encryption room) 'encrypted)
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.name") (event_id . "$n") (state_key . "")
                              (content . ((name . "dev")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (eq (neoment-room-encryption room) 'encrypted))
      (should (neoment-test-message-p "No new state for dev")))))

;; `u' on an invite sends nothing and adds no joined room (#109).
(ert-deftest neoment-rooms-refresh-state-invite ()
  (neoment-rooms-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "invroom")
    (neoment-rooms-test-at "invroom"
      (neoment-test-with-http (lambda (_) '(:ok nil))
        (neoment-rooms-refresh-room-state)
        (should-not neoment-test--requests)))
    (should (neoment-test-message-p "You cannot refresh the state of an invited room."))
    (should-not (neoment-has-room "!i:s"))))

(ert-deftest neoment-rooms-refresh-state-non-object-entries ()
  ;; Entries that are not objects are skipped, not fatal.
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (let ((debug-on-error nil))
      (neoment-test-with-http
          (lambda (_) '(:ok ("oops" 42 nil
                             ((type . "m.room.topic") (event_id . "$t")
                              (content . ((topic . "new")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state))))
    (should (neoment-test-message-p "State updated for dev"))
    (should (equal (neoment-room-topic (neoment-get-room "!r:s")) "new"))
    (let ((skips (seq-filter (lambda (m) (string-prefix-p "[Neoment] Skipped " m))
                             neoment-test--messages)))
      (should (= (length skips) 2))
      (should (seq-every-p (lambda (m) (eq (neoment-test-message-level m) 'warn))
                           skips)))))

(ert-deftest neoment-rooms-refresh-state-open-room-adds-no-message ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (neoment-room-set-tracked room t)
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.topic") (event_id . "$t") (sender . "@a:s")
                              (state_key . "") (content . ((topic . "new"))))
                             ((type . "m.room.canonical_alias") (event_id . "$c")
                              (sender . "@a:s") (state_key . "")
                              (content . ((alias . "#dev:s")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal (neoment-room-topic room) "new"))
      (should (equal (neoment-room-aliases room) '("#dev:s")))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-rooms-refresh-state-alternatives-changed ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      ;; The main address becomes an alternative: the flat list of
      ;; aliases stays the same.
      (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#a:s"))
            (neoment-room-aliases room) '("#dev:s" "#a:s"))
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.canonical_alias") (event_id . "$c")
                              (sender . "@a:s") (state_key . "")
                              (content . ((alt_aliases "#dev:s" "#a:s")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (equal (neoment-room-aliases room) '("#dev:s" "#a:s")))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal (neoment-room-canonical-alias room)
                     '(:alias nil :alt ("#dev:s" "#a:s")))))))

;; `u' applies `m.room.avatar' (#75).
(ert-deftest neoment-rooms-refresh-state-avatar-changed ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-avatar-url room) "mxc://s/old")
      (neoment-room-set-tracked room t)
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.avatar") (event_id . "$a") (sender . "@a:s")
                              (state_key . "") (content . ((url . "mxc://s/new")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal (neoment-room-avatar-url room) "mxc://s/new"))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-rooms-refresh-state-avatar-removed ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-avatar-url room) "mxc://s/old")
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.avatar") (event_id . "$a") (sender . "@a:s")
                              (state_key . "") (content . nil)))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "State updated for dev"))
      (should-not (neoment-room-avatar-url room)))))

(ert-deftest neoment-rooms-refresh-state-avatar-unchanged ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-avatar-url room) "mxc://s/a")
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.avatar") (event_id . "$a") (sender . "@a:s")
                              (state_key . "") (content . ((url . "mxc://s/a")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "No new state for dev"))
      (should (equal (neoment-room-avatar-url room) "mxc://s/a")))))

;; `u' applies `m.room.power_levels' and `m.room.create' and
;; re-renders the room buffer when they change.
(ert-deftest neoment-rooms-refresh-state-power-levels ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1))
          (refreshed nil))
      (cl-letf (((symbol-function 'neoment-room-refresh)
                 (lambda (room-id) (push room-id refreshed))))
        (neoment-test-with-http
            (lambda (_) '(:ok (((type . "m.room.power_levels") (event_id . "$p")
                                (sender . "@a:s") (state_key . "")
                                (content . ((events_default . 50)
                                            (users . ((@me:s . 0))))))
                               ((type . "m.room.create") (event_id . "$c")
                                (sender . "@a:s") (state_key . "")
                                (content . ((room_version . "12")))))))
          (neoment-rooms-test-at "dev 1m"
            (neoment-rooms-refresh-room-state))))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal refreshed '("!r:s")))
      (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))
      (should (equal (neoment-room-creators room) '("@a:s")))
      (should (neoment-room-creators-known room))
      (should-not (neoment-room-can-send-p room "m.room.message"))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-rooms-refresh-state-join-rules ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-join-rules room) '(:rule "invite" :allow nil))
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.join_rules") (event_id . "$j")
                              (sender . "@a:s") (state_key . "")
                              (content . ((join_rule . "public")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal (plist-get (neoment-room-join-rules room) :rule) "public")))))
(ert-deftest neoment-rooms-refresh-state-history-visibility ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-history-visibility room) "shared")
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.history_visibility") (event_id . "$h")
                              (sender . "@a:s") (state_key . "")
                              (content . ((history_visibility . "joined")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal (neoment-room-history-visibility room) "joined"))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-rooms-refresh-state-guest-access ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-guest-access room) "forbidden")
      (neoment-test-with-http
          (lambda (_) '(:ok (((type . "m.room.guest_access") (event_id . "$g")
                              (sender . "@a:s") (state_key . "")
                              (content . ((guest_access . "can_join")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "State updated for dev"))
      (should (equal (neoment-room-guest-access room) "can_join"))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-rooms-refresh-state-rerenders-room-info ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (setf (neoment-room-avatar-url room) "mxc://s/old")
      (save-window-excursion
        (let ((buffer (neoment-room-info-open "!r:s")))
          (unwind-protect
              (progn
                (should-not (string-search "No image" (with-current-buffer buffer
                                                        (buffer-string))))
                (neoment-test-with-http
                    (lambda (_) '(:ok (((type . "m.room.avatar") (event_id . "$a")
                                        (sender . "@a:s") (state_key . "")
                                        (content . nil)))))
                  (neoment-rooms-test-at "dev 1m"
                    (neoment-rooms-refresh-room-state)))
                (should (neoment-test-message-p "State updated for dev"))
                (should (string-search "No image" (with-current-buffer buffer
                                                    (buffer-string)))))
            (kill-buffer buffer)))))))

;; `u' keeps the line of an info window that is not selected (#75).
(ert-deftest neoment-rooms-refresh-state-room-info-keeps-window-line ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 1)
    (save-window-excursion
      (delete-other-windows)
      (let* ((buffer (neoment-room-info-open "!r:s"))
             (info-window (selected-window))
             (other (split-window))
             (scratch (get-buffer-create " *neoment-test-other*")))
        (unwind-protect
            (progn
              (set-window-buffer other scratch)
              (select-window other)
              (should (>= (with-current-buffer buffer
                            (count-lines (point-min) (point-max)))
                          6))
              (set-window-point info-window
                                (with-current-buffer buffer
                                  (save-excursion
                                    (goto-char (point-min))
                                    (forward-line 5)
                                    (point))))
              (with-current-buffer buffer (goto-char (point-min)))
              (neoment-room-info-refresh "!r:s")
              (should (eq (selected-window) other))
              (should (= (with-current-buffer buffer
                           (line-number-at-pos (window-point info-window)))
                         6)))
          (kill-buffer buffer)
          (kill-buffer scratch))))))

;; `u' with no new state leaves the open info buffer alone.
(ert-deftest neoment-rooms-refresh-state-unchanged-skips-room-info ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1))
          (refreshed nil))
      (setf (neoment-room-avatar-url room) "mxc://s/a")
      (save-window-excursion
        (let ((buffer (neoment-room-info-open "!r:s")))
          (unwind-protect
              (cl-letf (((symbol-function 'neoment-room-info-refresh)
                         (lambda (&rest _) (setq refreshed t))))
                (neoment-test-with-http
                    (lambda (_) '(:ok (((type . "m.room.avatar") (event_id . "$a")
                                        (sender . "@a:s") (state_key . "")
                                        (content . ((url . "mxc://s/a")))))))
                  (neoment-rooms-test-at "dev 1m"
                    (neoment-rooms-refresh-room-state)))
                (should (neoment-test-message-p "No new state for dev"))
                (should-not refreshed))
            (kill-buffer buffer)))))))

(ert-deftest neoment-rooms-refresh-state-alias-name ()
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "!r:s" :ago 1)))
      (setf (neoment-room-aliases room) '("#dev:s")))
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-rooms-test-at "#dev:s 1m"
        (neoment-rooms-refresh-room-state)))
    (should (neoment-test-message-p "Refreshing state for #dev:s..."))
    (should (neoment-test-message-p "No new state for #dev:s"))))

(ert-deftest neoment-rooms-navigation ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!a:s" "aaa" :ago 1 :message "hello")
    (neoment-rooms-test-room "!b:s" "bbb" :ago 2 :message "world")
    (neoment-rooms-test-at "aaa 1m"
      (neoment-rooms-next)
      (should (looking-at (concat "  " (neoment-icon 'room) "  bbb")))
      (neoment-rooms-previous)
      (should (looking-at (concat "  " (neoment-icon 'room) "  aaa")))
      ;; RET on a preview line.
      (forward-line 1)
      (neoment-rooms-enter)
      (should (neoment-test-message-p
               "No room found on this line. Position the cursor directly over the room name."))
      ;; End of list.
      (goto-char (point-max))
      (forward-line 0)
      (neoment-rooms-next)
      (should (neoment-test-message-p "No more rooms in this direction")))))

;;;; 4.7 Pickers

(ert-deftest neoment-rooms-open-room-is-space ()
  (neoment-rooms-test
    (save-window-excursion
      (let (spaces rooms)
        (cl-letf (((symbol-function 'neoment-space-open) (lambda (id) (push id spaces)))
                  ((symbol-function 'neoment-room-open) (lambda (id) (push id rooms))))
          ;; Not known locally: IS-SPACE decides.
          (neoment-rooms-open-room "!new:s" t)
          (neoment-rooms-open-room "!other:s"))
        (should (equal spaces '("!new:s")))
        (should (equal rooms '("!other:s")))))))

(ert-deftest neoment-rooms-open-room-when-free-minibuffer-busy ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev")
    (save-window-excursion
      (let ((window (selected-window))
            opened)
        (cl-letf (((symbol-function 'neoment-space-open) (lambda (id) (push id opened)))
                  ((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                  ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
          (should-not (neoment-rooms-open-room-when-free "!new:s" t "Emacs"))
          (should (neoment-test-message-p
                   "Emacs not opened: minibuffer is busy; open it from the room list"))
          ;; Without NAME: the display name, else the room id.
          (should-not (neoment-rooms-open-room-when-free "!r:s"))
          (should (neoment-test-message-p
                   "dev not opened: minibuffer is busy; open it from the room list"))
          (should-not (neoment-rooms-open-room-when-free "!unknown:s"))
          (should (neoment-test-message-p
                   "!unknown:s not opened: minibuffer is busy; open it from the room list")))
        (should-not opened)
        (should (eq (selected-window) window))))))

(ert-deftest neoment-rooms-open-room-when-free-minibuffer-free ()
  (neoment-rooms-test
    (save-window-excursion
      (let (spaces rooms)
        (cl-letf (((symbol-function 'neoment-space-open) (lambda (id) (push id spaces)))
                  ((symbol-function 'neoment-room-open) (lambda (id) (push id rooms)))
                  ((symbol-function 'active-minibuffer-window) #'ignore))
          (should (neoment-rooms-open-room-when-free "!new:s" t "Emacs"))
          (should (neoment-rooms-open-room-when-free "!other:s")))
        (should (equal spaces '("!new:s")))
        (should (equal rooms '("!other:s")))
        (should-not (neoment-test-message-p
                     "Emacs not opened: minibuffer is busy; open it from the room list"))))))

(ert-deftest neoment-rooms-join-or-knock-name ()
  ;; NAME names the joined room in messages, in place of ALIAS.
  (neoment-rooms-test
    (neoment-test-with-http (lambda (args)
                              (if (string-search "/join/" (plist-get args :url))
                                  '(:ok ((room_id . "!d:s")))
                                'pending))
      (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        (neoment-rooms-join-or-knock "!d:s" :alias "#dev:s" :name "Dev" :confirmed t)
        (should (neoment-test-message-p
                 "Dev not opened: minibuffer is busy; open it from the room list"))
        ;; Without NAME, ALIAS names it, as before.
        (neoment-rooms-join-or-knock "!d:s" :alias "#dev:s" :confirmed t)
        (should (neoment-test-message-p
                 "#dev:s not opened: minibuffer is busy; open it from the room list"))))))

(ert-deftest neoment-rooms-join-or-knock-name-not-knock-target ()
  ;; A knock still goes to ALIAS, else ROOM-ID, whatever NAME is.
  (neoment-rooms-test
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "")))
      (neoment-rooms-join-or-knock "!k:s" :name "Knocky" :join-rule "knock"
                                   :confirmed t))
    (should (seq-find (lambda (url) (string-search "/knock/%21k%3As" url))
                      (neoment-test-request-urls)))))

(ert-deftest neoment-rooms-pickers ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 5 :notifications 1)
    (neoment-rooms-test-room "!q:s" "quiet")
    (let ((sp (neoment-rooms-test-room "!sp:s" "Space")))
      (neoment-room-add-space-child sp "!r:s"))
    (let (got opened)
      (let ((neoment-room-picker-function
             (lambda (items callback prompt)
               (setq got (list items prompt))
               (funcall callback "!r:s"))))
        (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id) (setq opened id))))
          (neoment-pick-room)))
      (should (equal (cadr got) "Select a room:"))
      (should (member (cons (concat (neoment-icon 'room) "  Space/dev [5m] " (neoment-icon 'dot_circle)) "!r:s")
                      (car got)))
      (should (member (cons (concat (neoment-icon 'room) "  quiet") "!q:s") (car got)))
      (should (member (cons (concat (neoment-icon 'space) "  Space") "!sp:s") (car got)))
      (should (equal opened "!r:s")))
    (neoment-pick-open-room)
    (should (neoment-test-message-p "No open rooms"))
    ;; Default picker.
    (let (picked)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt items &rest _)
                   (should (equal prompt "Select a room: "))
                   (caar items))))
        (neoment-completing-read-picker '(("x" . "!x:s")) (lambda (id) (setq picked id))
                                        "Select a room:"))
      (should (equal picked "!x:s")))))

(ert-deftest neoment-rooms-pick-room-notifications-first ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!read:s" "Read" :ago 1)
    (neoment-rooms-test-room "!unread:s" "Unread" :ago 5 :unread t)
    (neoment-rooms-test-room "!notif:s" "Notif" :ago 60 :unread t :highlights 1)
    (let (ids)
      (cl-letf (((symbol-function 'neoment-rooms-pick)
                 (lambda (room-ids &rest _) (setq ids room-ids))))
        (neoment-pick-room))
      (should (equal ids '("!notif:s" "!unread:s" "!read:s"))))))

;;;; Re-render once shown and on text scale (#288)

(defmacro neoment-rooms-test-dirty (&rest body)
  "Run BODY in the rooms test env with a fresh dirty table and no timer.
The room list buffer is bound to `buffer' and killed afterwards."
  (declare (indent 0))
  `(neoment-rooms-test
     (neoment-rooms-test-room "!a:s" "alpha" :ago 1)
     (let ((neoment-ui--dirty (make-hash-table :test 'eq))
           (neoment-ui--timer nil)
           (buffer (neoment-rooms--get-buffer)))
       (cl-letf (((symbol-function 'run-with-idle-timer) (lambda (&rest _) 'timer)))
         (unwind-protect
             (save-window-excursion
               (delete-other-windows)
               ,@body)
           (kill-buffer buffer))))))

(ert-deftest neoment-rooms-refresh-hidden-schedules ()
  (neoment-rooms-test-dirty
    ;; Hidden: rendered, then scheduled once for when it is shown.
    (neoment-rooms-refresh)
    (neoment-rooms-refresh)
    (should (= (hash-table-count neoment-ui--dirty) 1))
    (should (eq (gethash buffer neoment-ui--dirty) #'neoment-rooms-refresh))
    ;; Still hidden: the flush skips it.
    (neoment-ui-flush)
    (should (gethash buffer neoment-ui--dirty))
    ;; Shown: the flush renders it and nothing is left.
    (set-window-buffer (selected-window) buffer)
    (neoment-ui-flush)
    (should (= (hash-table-count neoment-ui--dirty) 0))
    (with-current-buffer buffer
      (should (string-search "alpha" (buffer-string))))
    ;; Refreshing while shown schedules nothing.
    (neoment-rooms-refresh)
    (should (= (hash-table-count neoment-ui--dirty) 0))))

(ert-deftest neoment-rooms-text-scaled ()
  (neoment-rooms-test-dirty
    (with-current-buffer buffer
      (should (local-variable-p 'text-scale-mode-hook))
      (should (memq #'neoment-rooms--text-scaled text-scale-mode-hook))
      ;; No window: nothing is scheduled.
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
        (neoment-rooms--text-scaled))
      (should (= (hash-table-count neoment-ui--dirty) 0)))
    (set-window-buffer (selected-window) buffer)
    (with-current-buffer buffer
      ;; A terminal frame: nothing is scheduled.
      (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
        (neoment-rooms--text-scaled))
      (should (= (hash-table-count neoment-ui--dirty) 0))
      ;; A graphic frame: one render, however many steps.
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
        (neoment-rooms--text-scaled)
        (neoment-rooms--text-scaled))
      (should (= (hash-table-count neoment-ui--dirty) 1))
      (should (eq (gethash buffer neoment-ui--dirty) #'neoment-rooms-refresh))
      ;; A real `text-scale-increase' runs the hook and schedules one render.
      (clrhash neoment-ui--dirty)
      (unwind-protect
          (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
            (text-scale-increase 1))
        (text-scale-set 0))
      (should (= (hash-table-count neoment-ui--dirty) 1))
      (should (eq (gethash buffer neoment-ui--dirty) #'neoment-rooms-refresh)))))

;;;; Calls

(defun neoment-rooms-test-call-member (room-id key)
  "Give ROOM-ID an active call member KEY expiring in one hour."
  (puthash key (+ (neoment--now-ms) 3600000)
           (neoment-room-call-members (neoment-get-room room-id))))

(ert-deftest neoment-rooms-call-icon ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!r:s" "dev" :ago 5)
    (neoment-rooms-test-call-member "!r:s" "_@alice:s_DEV")
    (let* ((text (neoment-rooms-test-render))
           (line (concat "  " (neoment-icon 'room) "  dev " (neoment-icon 'call) " 5m"))
           (pos (string-search line (substring-no-properties text))))
      (should pos)
      (should (eq (get-text-property
                   (+ pos (length (concat "  " (neoment-icon 'room) "  dev ")))
                   'face text)
                  'neoment-room-call)))
    ;; The member leaves: no icon after the next render.
    (neoment-events-handle
     (neoment-get-room "!r:s")
     (neoment-test-event "org.matrix.msc3401.call.member" :state-key "_@alice:s_DEV"
                         :ts (neoment--now-ms) :content nil))
    (should (member (concat "  " (neoment-icon 'room) "  dev 5m")
                    (neoment-rooms-test-lines)))))

(ert-deftest neoment-rooms-call-icon-render-now ()
  ;; The icon is judged at the render's time, and rendering prunes nothing.
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 5))
          (with-icon (concat "  " (neoment-icon 'room) "  dev "
                             (neoment-icon 'call) " 5m")))
      (puthash "k" (+ (truncate (* 1000 neoment-rooms-test-now)) 1000)
               (neoment-room-call-members room))
      (should (member with-icon (neoment-rooms-test-lines)))
      (let ((neoment-rooms-test-now (+ neoment-rooms-test-now 2)))
        (should-not (string-search
                     (neoment-icon 'call)
                     (substring-no-properties (neoment-rooms-test-render)))))
      (should (= (hash-table-count (neoment-room-call-members room)) 1)))))

(ert-deftest neoment-rooms-call-icon-plain ()
  (neoment-rooms-test
    (let ((neoment-icons neoment-plain-icons))
      (should (equal (neoment-icon 'call) "☎"))
      (neoment-rooms-test-room "!r:s" "dev" :ago 5)
      (neoment-rooms-test-call-member "!r:s" "k")
      (should (member (concat "  " (neoment-icon 'room) "  dev ☎ 5m")
                      (neoment-rooms-test-lines))))))

(ert-deftest neoment-rooms-call-icon-in-spaces ()
  (neoment-rooms-test
    (let ((space (neoment-rooms-test-room "!sp:s" "space" :ago 1)))
      (setf (neoment-room-room-type space) "m.space"
            (neoment-room-space-rooms space) '("!a:s")))
    (neoment-rooms-test-room "!a:s" "a" :ago 1)
    (neoment-rooms-test-call-member "!a:s" "k")
    (neoment-rooms-test-lines)            ; loads the fold state
    (setq neoment-rooms--fold-spaces '(("!sp:s")))
    (should (member (concat "    " (neoment-icon 'room) "  a "
                            (neoment-icon 'call) " 1m")
                    (neoment-rooms-test-lines)))))

(ert-deftest neoment-rooms-open-call ()
  (neoment-rooms-test
    (neoment-rooms-test-room "!abc:s" "dev" :ago 1)
    (let (urls)
      (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url urls))))
        (neoment-rooms-test-at "dev 1m"
          (should (eq (key-binding "Z") #'neoment-rooms-open-call))
          (neoment-rooms-open-call))
        (should (equal urls '("https://app.element.io/#/room/%21abc%3As")))
        (setq urls nil)
        (neoment-rooms-test-at "Rooms (1)"
          (neoment-rooms-open-call))
        (should-not urls)
        (should (neoment-test-message-p
                 "No room found on this line. Position the cursor directly over the room name."))))))

(ert-deftest neoment-rooms-open-call-literal-percent ()
  ;; Only %s is replaced: a literal %23 in the format stays.
  (neoment-rooms-test
    (let ((neoment-call-url-format "https://call.example.org/%23/room/%s?x=%25")
          urls)
      (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url urls))))
        (neoment-rooms--browse-call "!abc:s"))
      (should (equal urls '("https://call.example.org/%23/room/%21abc%3As?x=%25"))))))

(ert-deftest neoment-rooms-refresh-state-call-member ()
  ;; `u' applies call member state, and a call found counts as a change.
  (neoment-rooms-test
    (let ((room (neoment-rooms-test-room "!r:s" "dev" :ago 1)))
      (should-not (neoment-room-call-active-p room))
      (neoment-test-with-http
          (lambda (_) `(:ok (((type . "org.matrix.msc3401.call.member")
                              (event_id . "$c") (sender . "@alice:s")
                              (state_key . "_@alice:s_DEV")
                              (origin_server_ts . ,(neoment--now-ms))
                              (content . ((application . "m.call")
                                          (call_id . "") (device_id . "DEV")
                                          (scope . "m.room")))))))
        (neoment-rooms-test-at "dev 1m"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-room-call-active-p room))
      (should (neoment-test-message-p "State updated for dev"))
      (should (zerop (hash-table-count (neoment-room-messages room))))
      ;; The same state again reports no change.
      (neoment-test-with-http
          (lambda (_) `(:ok (((type . "m.rtc.member")
                              (event_id . "$c2") (sender . "@alice:s")
                              (state_key . "_@alice:s_DEV")
                              (origin_server_ts . ,(neoment--now-ms))
                              (content . ((application . "m.call")
                                          (call_id . "") (device_id . "DEV")
                                          (scope . "m.room")))))))
        (neoment-rooms-test-at "dev"
          (neoment-rooms-refresh-room-state)))
      (should (neoment-test-message-p "No new state for dev")))))

(provide 'neoment-rooms-test)
;;; neoment-rooms-test.el ends here
