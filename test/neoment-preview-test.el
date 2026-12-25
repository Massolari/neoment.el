;;; neoment-preview-test.el --- Tests for room previews  -*- lexical-binding: t; -*-

;;; Commentary:

;; Previewing a room without joining it: the shared renderer and the
;; helpers it relies on, the preview registry, alias resolution, the
;; preview command and buffer, joining from the preview, and the
;; guarantee that nothing is sent to or stored for a previewed room.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-preview)

(defvar neoment-preview-test--deferred nil
  "Functions deferred with `neoment--defer', as (FUNCTION . ARGS), newest first.")

(defvar neoment-preview-test--handler nil
  "Function answering the requests of `neoment-preview-test'.")

(defmacro neoment-preview-test (&rest body)
  "Run BODY with a client @me:s, captured messages and no network.
Requests are answered by `neoment-preview-test--handler', pending by
default.  Deferred functions are recorded in
`neoment-preview-test--deferred'.  Preview and room buffers left by
BODY are killed."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-room-time-zone "UTC0")
             (neoment-icons neoment-default-icons)
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
             (neoment-preview-test--deferred nil)
             (neoment-preview-test--handler (lambda (_) 'pending)))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (clrhash neoment-room--style-cache)
         (cl-letf (((symbol-function 'neoment--defer)
                    (lambda (function &rest args)
                      (push (cons function args) neoment-preview-test--deferred))))
           (neoment-test-with-http (lambda (args)
                                     (funcall neoment-preview-test--handler args))
             (save-window-excursion
               (unwind-protect (progn ,@body)
                 (dolist (buffer (buffer-list))
                   (when (memq (buffer-local-value 'major-mode buffer)
                               '(neoment-preview-mode neoment-room-mode
                                 neoment-space-mode neoment-room-directory-mode))
                     (kill-buffer buffer)))))))))))

(defun neoment-preview-test-route (&rest routes)
  "Set the handler to answer by URL with ROUTES.
ROUTES is a plist from a URL substring to a result, or to a function
called with the request and returning the result.  Unmatched requests
stay pending."
  (setq neoment-preview-test--handler
        (lambda (args)
          (let ((url (plist-get args :url))
                (result 'pending)
                (rest routes))
            (while rest
              (when (string-search (car rest) url)
                (let ((value (cadr rest)))
                  (setq result (if (functionp value) (funcall value args) value)
                        rest nil)))
              (setq rest (cddr rest)))
            result))))

(defun neoment-preview-test-message (id sender body ts)
  "Return an `m.room.message' event ID from SENDER with BODY at TS."
  (neoment-test-event "m.room.message" :id id :sender sender :ts ts
                      :content `((msgtype . "m.text") (body . ,body))))

(defun neoment-preview-test-member (user name)
  "Return the member event of USER with display NAME."
  (neoment-test-event "m.room.member" :id (concat "$m-" user) :sender user
                      :state-key user :ts 1
                      :content `((membership . "join") (displayname . ,name))))

(defun neoment-preview-test-page (&optional end events state)
  "Return a /messages result with EVENTS (newest first), STATE and END.
EVENTS default to a message from @a:s (Alice) and one from @b:s (Bob)."
  (list :ok `((chunk . ,(or events
                            (list (neoment-preview-test-message "$2" "@b:s" "second" 2000)
                                  (neoment-preview-test-message "$1" "@a:s" "first" 1000))))
              (state . ,(or state
                            (list (neoment-preview-test-member "@a:s" "Alice")
                                  (neoment-preview-test-member "@b:s" "Bob"))))
              ,@(and end `((end . ,end)))
              (start . "s0"))))

(defun neoment-preview-test-summary (&rest props)
  "Return a room summary result with PROPS.
PROPS keys are :name, :alias, :topic, :world-readable, :rule, :type
and :membership."
  (let ((summary '((room_id . "!r:s"))))
    (dolist (pair '((:name . name) (:alias . canonical_alias) (:topic . topic)
                    (:world-readable . world_readable) (:rule . join_rule)
                    (:type . room_type) (:membership . membership)))
      (when (plist-member props (car pair))
        (setq summary (append summary (list (cons (cdr pair)
                                                  (plist-get props (car pair))))))))
    (list :ok summary)))

(defun neoment-preview-test-requests (part)
  "Return the captured requests whose URL contains PART."
  (seq-filter (lambda (r) (string-search part (plist-get r :url)))
              neoment-test--requests))

(defun neoment-preview-test-buffer ()
  "Return the only preview buffer, or nil."
  (let ((buffers (neoment-preview--buffers)))
    (should (<= (length buffers) 1))
    (car buffers)))

(defun neoment-preview-test-text (buffer)
  "Return the text of BUFFER without properties."
  (with-current-buffer buffer
    (buffer-substring-no-properties (point-min) (point-max))))

(defun neoment-preview-test-open (&optional summary page via)
  "Preview !r:s through VIA with SUMMARY and PAGE as the answers.
Return the preview buffer."
  (neoment-preview-test-route
   "/room_summary/" (or summary (neoment-preview-test-summary
                                 :name "Emacs" :topic "All things Emacs"
                                 :world-readable t :rule "public"))
   "/messages" (or page (neoment-preview-test-page "t1")))
  (neoment-preview-room "!r:s" via)
  (neoment-preview-test-buffer))

(defun neoment-preview-test-member-of (room-id)
  "Make the user a member of the joined room ROOM-ID and return it."
  (let ((room (neoment-get-room room-id)))
    (puthash "@me:s" t (neoment-room-members room))
    room))

(defconst neoment-preview-test-send-paths
  '("/send/" "/redact/" "/receipt/" "/read_markers" "/account_data/" "/typing/"
    "/join/" "/knock/" "/leave")
  "URL parts of requests that write to a room.")

(defun neoment-preview-test-sent-p ()
  "Return non-nil when a request writing to a room was captured."
  (seq-some (lambda (url)
              (seq-some (lambda (part) (string-search part url))
                        neoment-preview-test-send-paths))
            (neoment-test-request-urls)))

;;;; Shared renderer

(defun neoment-preview-test-message-lines (text)
  "Return the lines of TEXT that belong to a message and are not decoration."
  (let (lines)
    (dolist (line (split-string text "\n"))
      (when (and (> (length line) 0)
                 (get-text-property 0 'neoment-message line)
                 (not (get-text-property 0 'neoment-decoration line)))
        (push (substring-no-properties line) lines)))
    (nreverse lines)))

(ert-deftest neoment-preview-render-read-only ()
  (neoment-preview-test
    (let ((room (neoment-get-room "!r:s"))
          (neoment-show-read-receipts t))
      (neoment-room-set-tracked room t)
      (neoment-test-set-member-name "!r:s" "@a:s" "Alice")
      (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
      (puthash "$1" (neoment-message--create :id "$1" :sender "@a:s" :content "one"
                                             :timestamp 1000
                                             :reactions '(("👍" ("$x" . "@b:s"))))
               (neoment-room-messages room))
      (puthash "$2" (neoment-message--create :id "$2" :sender "@b:s" :content "two"
                                             :timestamp 2000)
               (neoment-room-messages room))
      (puthash "$3" (neoment-message--create :id "$3" :sender "@a:s" :content "three"
                                             :timestamp 3000)
               (neoment-room-messages room))
      (setf (neoment-room-fully-read room) "$1"
            (neoment-room-typing room) '("@a:s")
            (neoment-room-power-levels room)
            '(:users nil :users-default nil :events nil :events-default 50))
      (puthash "main" (let ((h (make-hash-table :test 'equal)))
                        (puthash "@b:s" '(:event-id "$2" :ts 2500) h)
                        h)
               (neoment-room-receipts room))
      (let ((normal (neoment-room-render-room room))
            (read-only (neoment-room-render-room room nil t)))
        ;; The full render has every decoration.
        (should (string-search "New messages" normal))
        (should (string-search "Typing: Alice" normal))
        (should (string-search "Read by Bob" normal))
        (should (string-search neoment-no-post-permission-message normal))
        ;; The read-only render has none of them, and the same messages.
        (should-not (string-search "New messages" read-only))
        (should-not (string-search "Typing:" read-only))
        (should-not (string-search "Read by" read-only))
        (should-not (string-search neoment-no-post-permission-message read-only))
        (should (equal (neoment-preview-test-message-lines normal)
                       (neoment-preview-test-message-lines read-only)))
        ;; Reaction bubbles have a keymap only in the full render.
        (let ((pos (text-property-not-all 0 (length normal) 'neoment-reaction nil normal)))
          (should (eq (get-text-property pos 'keymap normal) neoment-room-reaction-map)))
        (let ((pos (text-property-not-all 0 (length read-only) 'neoment-reaction nil
                                          read-only)))
          (should pos)
          (should-not (get-text-property pos 'keymap read-only))
          (should-not (text-property-not-all 0 (length read-only) 'keymap nil read-only)))))))

;;;; Buffer room accessor

(ert-deftest neoment-preview-buffer-room-creates-no-room ()
  (neoment-preview-test
    (with-temp-buffer
      (insert (propertize "line\n" 'neoment-message "$x" 'neoment-image-anchor t))
      (goto-char (point-min))
      (should-not neoment--room-id)
      (should-not (neoment-room--buffer-room))
      (should-not (neoment-room-message-at-point t))
      (neoment-room-show-event)
      (should-not (neoment-room--goto-message "$nope"))
      (neoment-room-toggle-reply-quote)
      (neoment-room--load-and-find (current-buffer) "$nope")
      (neoment-media-add-images)
      (should-not (neoment-media--create-image "/tmp/none.png" "$x" nil))
      (should (stringp (neoment-media-popup-text
                        '(neoment-reaction (:key "👍" :senders ("@a:s"))))))
      (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))
      ;; Only the profile of the reaction sender, for its name.
      (should-not (seq-remove (lambda (url) (string-search "/profile/" url))
                              (neoment-test-request-urls))))))

(ert-deftest neoment-preview-buffer-room-in-preview ()
  (neoment-preview-test
    (let ((room (neoment-room--create :id "!p:s" :name "P" :is-tracked t)))
      (puthash "$x" (neoment-message--create :id "$x" :sender "@a:s" :content "hi"
                                             :timestamp 1)
               (neoment-room-messages room))
      (with-temp-buffer
        (setq neoment-preview--room room)
        (insert (propertize "line\n" 'neoment-message "$x"))
        (goto-char (point-min))
        (should (eq (neoment-room--buffer-room) room))
        (should (equal (neoment-message-id (neoment-room-message-at-point)) "$x"))
        (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))))))

;;;; History of a room struct

(ert-deftest neoment-preview-fetch-history-of-struct ()
  (neoment-preview-test
    (let ((room (neoment-room--create :id "!p:s" :name "P" :is-tracked t))
          (done nil))
      (neoment-preview-test-route "/messages" (neoment-preview-test-page "t1"))
      (neoment-room--fetch-history room (lambda (r) (setq done r))
                                   '((filter . "{\"lazy_load_members\":true}")))
      (should (equal done '(:ok nil)))
      (let ((query (plist-get (car neoment-test--requests) :query)))
        (should (equal (alist-get 'dir query) "b"))
        (should (equal (alist-get 'limit query) "20"))
        (should (equal (alist-get 'filter query) "{\"lazy_load_members\":true}"))
        (should-not (assq 'from query)))
      (should (string-search "/rooms/%21p%3As/messages"
                             (plist-get (car neoment-test--requests) :url)))
      (should (neoment-room-get-message room "$1"))
      (should (neoment-room-get-message room "$2"))
      (should (equal (neoment-room-prev-batch room) "t1"))
      ;; The next page goes from the token.
      (neoment-room--fetch-history room #'ignore)
      (should (equal (alist-get 'from (plist-get (cadr (neoment-preview-test-requests
                                                        "/messages"))
                                                 :query))
                     "t1"))
      (should (zerop (hash-table-count (neoment-client-rooms neoment--client)))))))

;;;; Send commands outside room buffers

(defconst neoment-preview-test-send-commands
  '(neoment-room-compose neoment-room-reply neoment-room-edit neoment-room-open-thread
    neoment-room-react-emoji neoment-room-react-text neoment-room-toggle-reaction-at-point
    neoment-room-redact neoment-room-set-read-marker neoment-room-leave
    neoment-room-upload neoment-room-upload-clipboard-image
    neoment-room-send-sticker)
  "Room commands that write to a room.")

(defun neoment-preview-test-run-send-commands ()
  "Run every send command in the current buffer.
Each must signal `Not in a room buffer' before asking anything."
  (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (error "Asked")))
            ((symbol-function 'read-file-name) (lambda (&rest _) (error "Asked")))
            ((symbol-function 'completing-read) (lambda (&rest _) (error "Asked")))
            ((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked")))
            ((symbol-function 'neoment-compose-open) (lambda (&rest _) (error "Composed"))))
    (dolist (command neoment-preview-test-send-commands)
      (let ((err (should-error (call-interactively command) :type 'user-error)))
        (should (equal (cadr err) "Not in a room buffer"))))))

(ert-deftest neoment-preview-send-commands-outside-room-buffer ()
  (neoment-preview-test
    (neoment-preview-test-member-of "!r:s")
    (with-temp-buffer
      ;; Even with a room id, a buffer that is not a room buffer.
      (setq neoment--room-id "!r:s")
      (neoment-preview-test-run-send-commands))
    (should-not neoment-test--requests)))

(ert-deftest neoment-preview-send-commands-in-room-buffer ()
  (neoment-preview-test
    (neoment-preview-test-member-of "!r:s")
    (with-temp-buffer
      (neoment-room-mode)
      (setq neoment--room-id "!r:s")
      (let (composed)
        (cl-letf (((symbol-function 'neoment-compose-open)
                   (lambda (room-id &rest _) (setq composed room-id))))
          (neoment-room-compose))
        (should (equal composed "!r:s"))))))

;;;; Registry

(ert-deftest neoment-preview-registry-names ()
  (neoment-preview-test
    (let ((room (neoment-room--create :id "!p:s" :name "Preview room" :is-tracked t)))
      (neoment-room-set-member-name room "@a:s" "Alice" 1)
      (should (equal (neoment-room-display-name "!p:s") "!p:s"))
      (should (equal (neoment-display-name "@a:s" "!p:s") "@a:s"))
      (neoment-client-add-preview-room room)
      (should (eq (neoment-preview-room-get "!p:s") room))
      (should (equal (neoment-room-display-name "!p:s") "Preview room"))
      (should (equal (neoment-display-name "@a:s" "!p:s") "Alice"))
      ;; Not a joined room, not listed, not saved.
      (should-not (neoment-has-room "!p:s"))
      (should-not (neoment-rooms))
      (should-not (string-search "!p:s" (neoment-json-encode (neoment-storage-cache-json))))
      ;; A joined room of the same id wins.
      (let ((joined (neoment-get-room "!p:s")))
        (setf (neoment-room-name joined) "Joined room")
        (neoment-room-set-member-name joined "@a:s" "Alice J" 1))
      (should (equal (neoment-room-display-name "!p:s") "Joined room"))
      (should (equal (neoment-display-name "@a:s" "!p:s") "Alice J"))
      (neoment-remove-room "!p:s")
      ;; Removal only drops the registered struct.
      (neoment-client-remove-preview-room
       (neoment-room--create :id "!p:s" :name "Other"))
      (should (eq (neoment-preview-room-get "!p:s") room))
      (neoment-client-remove-preview-room room)
      (should-not (neoment-preview-room-get "!p:s")))))

;;;; Alias resolution API

(ert-deftest neoment-preview-resolve-alias-api ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/directory/room/" '(:ok ((room_id . "!e:matrix.org") (servers "matrix.org" "s2"))))
    (let (result)
      (neoment-api-resolve-alias "#emacs:matrix.org" (lambda (r) (setq result r)))
      (let ((req (car neoment-test--requests)))
        (should (memq (plist-get req :method) '(nil get)))
        (should (equal (plist-get req :url)
                       "https://hs.example/_matrix/client/v3/directory/room/%23emacs%3Amatrix.org")))
      (should (equal result '(:ok ("!e:matrix.org" "matrix.org" "s2")))))
    (neoment-preview-test-route
     "/directory/room/" '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found")))
    (let (result)
      (neoment-api-resolve-alias "#nope:s" (lambda (r) (setq result r)))
      (should (equal (plist-get (plist-get result :error) :errcode) "M_NOT_FOUND")))))

;;;; Preview mode

(ert-deftest neoment-preview-mode-keymap ()
  (let ((bound '(("n" . neoment-room-next-message)
                 ("p" . neoment-room-previous-message)
                 ("P" . neoment-preview-load-previous)
                 ("R" . neoment-room-goto-replied)
                 ("TAB" . neoment-room-toggle-reply-quote)
                 ("o" . neoment-room-open-attachment)
                 ("O" . neoment-room-open-attachment-with)
                 ("s" . neoment-room-save-attachment)
                 ("z" . neoment-room-toggle-image-zoom)
                 ("V" . neoment-room-show-event)
                 ("j" . neoment-preview-join)
                 ("g" . revert-buffer)
                 ("q" . neoment-preview-quit)
                 ("f" . neoment-pick-room)
                 ("F" . neoment-pick-open-room)
                 ("l" . neoment-toggle-rooms-list)
                 ("?" . describe-mode))))
    (pcase-dolist (`(,key . ,command) bound)
      (should (eq (keymap-lookup neoment-preview-mode-map key) command)))
    ;; Exactly those keys in the map itself.
    (let (keys)
      (map-keymap-internal (lambda (event _) (push event keys)) neoment-preview-mode-map)
      (should (equal (sort (mapcar (lambda (e) (key-description (vector e))) keys)
                           #'string<)
                     (sort (mapcar #'car bound) #'string<))))
    (dolist (key '("RET" "r" "e" "t" "a" "A" "d" "w" "m" "W" "L" "u" "U" "i" "N"))
      (let ((command (keymap-lookup neoment-preview-mode-map key)))
        (should-not (and command
                         (string-prefix-p "neoment-" (symbol-name command))))))))

(ert-deftest neoment-preview-quit-kills-preview-buffers ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (should (buffer-live-p buffer))
      (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore)
                ((symbol-function 'neoment-http-shutdown) #'ignore)
                ((symbol-function 'neoment-auth-cancel-pending) #'ignore)
                ((symbol-function 'neoment-player--stop) #'ignore)
                ((symbol-function 'neoment-media-shutdown) #'ignore)
                ((symbol-function 'neoment-notify-shutdown) #'ignore))
        (neoment-quit))
      (should-not (buffer-live-p buffer))
      (should-not (neoment-preview-room-get "!r:s")))))

;;;; Preview command

(ert-deftest neoment-preview-command-input-checks ()
  (let ((neoment--client nil))
    (neoment-test-with-messages
      (neoment-test-with-http (lambda (_) (error "No request expected"))
        (neoment-preview-room "!r:s")
        (should (neoment-test-message-p "Not logged in"))
        (should-not neoment-test--requests))))
  (neoment-preview-test
    (neoment-preview-room "  ")
    (should (neoment-test-message-p "Enter a room id or alias to preview"))
    (neoment-preview-room "@bob:s")
    (should (neoment-test-message-p
             "Cannot preview the user @bob:s; enter a room id or alias"))
    (should-not neoment-test--requests)
    ;; Interactive: reads the target, trimmed.
    (cl-letf (((symbol-function 'read-string)
               (lambda (prompt &rest _)
                 (should (equal prompt "Room id or alias: "))
                 "  #emacs:matrix.org ")))
      (call-interactively #'neoment-preview-room))
    (should (equal (neoment-test-request-urls)
                   '("https://hs.example/_matrix/client/v3/directory/room/%23emacs%3Amatrix.org")))))

(ert-deftest neoment-preview-command-joined-room ()
  (neoment-preview-test
    (neoment-preview-test-member-of "!r:s")
    (let (opened)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened))))
        (neoment-preview-room "!r:s"))
      (should (equal opened '("!r:s")))
      (should (neoment-test-message-p "Room !r:s already joined. Opening..."))
      (should-not (neoment-preview-test-requests "/messages"))
      (should-not (neoment-preview-test-buffer)))))

(ert-deftest neoment-preview-command-space ()
  (neoment-preview-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-space-open) (lambda (id) (push id opened))))
        (neoment-preview-test-route
         "/directory/room/" '(:ok ((room_id . "!club:s") (servers "s")))
         "/room_summary/" (neoment-preview-test-summary :type "m.space" :world-readable t))
        (neoment-preview-room "#club:s"))
      (should (equal opened '("!club:s")))
      (should-not (neoment-preview-test-requests "/join/"))
      (should-not (neoment-preview-test-requests "/messages"))
      (should-not (neoment-preview-test-buffer)))))

(ert-deftest neoment-preview-command-space-minibuffer-busy ()
  (neoment-preview-test
    (let ((window (selected-window))
          opened)
      (cl-letf (((symbol-function 'neoment-space-open) (lambda (id) (push id opened)))
                ((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        (neoment-preview-test-route
         "/directory/room/" '(:ok ((room_id . "!club:s") (servers "s")))
         "/room_summary/" (neoment-preview-test-summary :type "m.space" :world-readable t))
        (neoment-preview-room "#club:s")
        ;; The summary's alias names the space when it has one.
        (neoment-preview-test-route
         "/directory/room/" '(:ok ((room_id . "!club:s") (servers "s")))
         "/room_summary/" (neoment-preview-test-summary :type "m.space" :alias "#the-club:s"
                                                        :world-readable t))
        (neoment-preview-room "!club:s"))
      (should-not opened)
      (should (eq (selected-window) window))
      (should (neoment-test-message-p
               "#club:s not opened: minibuffer is busy; open it from the room list"))
      (should (neoment-test-message-p
               "#the-club:s not opened: minibuffer is busy; open it from the room list"))
      (should-not (neoment-preview-test-requests "/messages"))
      (should-not (neoment-preview-test-buffer)))))

(defconst neoment-preview-test--busy
  "not opened: minibuffer is busy; preview it again"
  "End of the message shown when a preview meets a busy minibuffer.")

(defun neoment-preview-test-busy-p (name)
  "Return non-nil when the busy-minibuffer message naming NAME was shown."
  (neoment-test-message-p (format "Preview of %s %s" name neoment-preview-test--busy)))

(defun neoment-preview-test-hide (buffer)
  "Show another buffer in the windows of BUFFER; return that buffer."
  (let ((other (get-buffer-create " *neoment-preview-test-other*")))
    (dolist (window (get-buffer-window-list buffer nil t))
      (set-window-buffer window other))
    (should-not (get-buffer-window buffer t))
    other))

;; The first page arrives in a server reply: no preview buffer is
;; created over a busy minibuffer, and the reply quotes the page cached
;; are forgotten with the dropped room.
(ert-deftest neoment-preview-command-first-page-minibuffer-busy ()
  (neoment-preview-test
    (let ((window (selected-window))
          (reply (neoment-test-event
                  "m.room.message" :id "$3" :sender "@b:s" :ts 3000
                  :content '((msgtype . "m.text") (body . "reply")
                             (m.relates_to
                              (m.in_reply_to (event_id . "$1")))))))
      (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        (should-not (neoment-preview-test-open
                     nil
                     (neoment-preview-test-page
                      "t1"
                      (list (neoment-preview-test-message "$4" "@a:s" "newest" 4000)
                            reply
                            (neoment-preview-test-message "$1" "@a:s" "first" 1000))))))
      (should (neoment-preview-test-requests "/messages"))
      (should (eq (selected-window) window))
      (should-not (neoment-preview-room-get "!r:s"))
      (should-not (cl-loop for key being the hash-keys of neoment-events--reply-cache
                           thereis (string-prefix-p "!r:s " key)))
      (should (neoment-preview-test-busy-p "Emacs")))))

(ert-deftest neoment-preview-reload-hidden-minibuffer-busy ()
  (neoment-preview-test
    (let* ((buffer (neoment-preview-test-open))
           (other (neoment-preview-test-hide buffer))
           (window (selected-window)))
      (unwind-protect
          (progn
            (neoment-preview-test-route
             "/room_summary/" (neoment-preview-test-summary :name "Emacs" :world-readable t)
             "/messages" (neoment-preview-test-page
                          "t9" (list (neoment-preview-test-message "$9" "@b:s" "newest" 9000))))
            (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
              (with-current-buffer buffer
                (call-interactively (keymap-lookup neoment-preview-mode-map "g"))))
            (should (buffer-live-p buffer))
            (should (string-search "newest" (neoment-preview-test-text buffer)))
            (should-not (get-buffer-window buffer t))
            (should (eq (selected-window) window))
            (should (neoment-preview-test-busy-p "Emacs")))
        (kill-buffer other)))))

(ert-deftest neoment-preview-command-alias-to-preview-minibuffer-busy ()
  (neoment-preview-test
    (let* ((buffer (neoment-preview-test-open))
           (other (neoment-preview-test-hide buffer))
           (window (selected-window)))
      (unwind-protect
          (progn
            (setq neoment-test--requests nil)
            (neoment-preview-test-route
             "/directory/room/" '(:ok ((room_id . "!r:s") (servers "s")))
             "/room_summary/" (neoment-preview-test-summary :name "Emacs" :world-readable t)
             "/messages" (neoment-preview-test-page "t1"))
            (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
              (neoment-preview-room "#emacs:s"))
            (should (neoment-preview-test-requests "/directory/room/"))
            (should-not (neoment-preview-test-requests "/room_summary/"))
            (should-not (neoment-preview-test-requests "/messages"))
            (should-not (get-buffer-window buffer t))
            (should (eq (selected-window) window))
            (should (neoment-preview-test-busy-p "#emacs:s")))
        (kill-buffer other)))))

;; The alias resolves in a server reply: a joined room it names is not
;; opened over a busy minibuffer.
(ert-deftest neoment-preview-command-alias-to-joined-room-minibuffer-busy ()
  (neoment-preview-test
    (neoment-preview-test-member-of "!r:s")
    (let ((window (selected-window))
          opened)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                ((symbol-function 'neoment-space-open) (lambda (id) (push id opened)))
                ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        (neoment-preview-test-route
         "/directory/room/" '(:ok ((room_id . "!r:s") (servers "s"))))
        (neoment-preview-room "#dev:s"))
      (should-not opened)
      (should (eq (selected-window) window))
      (should (neoment-test-message-p
               "#dev:s not opened: minibuffer is busy; open it from the room list"))
      (should-not (neoment-test-message-p "Room #dev:s already joined. Opening..."))
      (should-not (neoment-preview-test-requests "/room_summary/"))
      (should-not (neoment-preview-test-buffer)))))

(ert-deftest neoment-preview-command-summary-joined-minibuffer-busy ()
  (neoment-preview-test
    (let ((window (selected-window))
          opened)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                ((symbol-function 'neoment-space-open) (lambda (id) (push id opened)))
                ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        (neoment-preview-test-route
         "/room_summary/" (neoment-preview-test-summary :membership "join"
                                                        :world-readable t))
        (neoment-preview-room "!x:s"))
      (should-not opened)
      (should (eq (selected-window) window))
      (should (neoment-test-message-p
               "!x:s not opened: minibuffer is busy; open it from the room list"))
      (should-not (neoment-test-message-p "Room !x:s already joined. Opening..."))
      (should-not (neoment-preview-test-requests "/messages"))
      (should-not (neoment-preview-test-buffer)))))

(ert-deftest neoment-preview-command-alias-resolution ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/directory/room/" '(:ok ((room_id . "!e:matrix.org") (servers "matrix.org" "s2")))
     "/room_summary/" (neoment-preview-test-summary :world-readable t)
     "/messages" (neoment-preview-test-page "t1"))
    (neoment-preview-room "#emacs:matrix.org")
    (let ((summary (car (neoment-preview-test-requests "/room_summary/"))))
      (should (string-suffix-p "/room_summary/%21e%3Amatrix.org" (plist-get summary :url)))
      (should (member "s2" (alist-get 'via (plist-get summary :query)))))
    (should (string-search "/rooms/%21e%3Amatrix.org/messages"
                           (plist-get (car (neoment-preview-test-requests "/messages")) :url)))
    (let ((buffer (neoment-preview-test-buffer)))
      (should buffer)
      (with-current-buffer buffer
        (should (member "s2" neoment-preview--via))
        (should (equal neoment-preview--alias "#emacs:matrix.org"))))))

(ert-deftest neoment-preview-command-unknown-alias ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/directory/room/" '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Room alias not found")))
    (neoment-preview-room "#nope:s")
    (should (neoment-test-message-p "Room #nope:s not found"))
    (should-not (neoment-preview-test-buffer))
    (should-not (neoment-preview-test-requests "/messages"))))

(ert-deftest neoment-preview-command-requests ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/room_summary/" (neoment-preview-test-summary :world-readable t)
     "/messages" (neoment-preview-test-page "t1"))
    (neoment-preview-room "!r:s" '("other.org"))
    (let ((summary (car (neoment-preview-test-requests "/room_summary/")))
          (messages (car (neoment-preview-test-requests "/messages"))))
      (should (string-suffix-p "/_matrix/client/v1/room_summary/%21r%3As"
                               (plist-get summary :url)))
      (should (member "other.org" (alist-get 'via (plist-get summary :query))))
      (should (string-suffix-p "/_matrix/client/v3/rooms/%21r%3As/messages"
                               (plist-get messages :url)))
      (let ((query (plist-get messages :query)))
        (should (equal (alist-get 'dir query) "b"))
        (should (equal (alist-get 'limit query) "20"))
        (should (string-search "\"lazy_load_members\":true" (alist-get 'filter query)))
        (should-not (assq 'from query))))
    ;; The summary goes first, and the room state is never requested.
    (should (string-search "/room_summary/" (car (neoment-test-request-urls))))
    (should-not (neoment-preview-test-requests "/state"))))

(ert-deftest neoment-preview-command-summary-unavailable ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open
                   '(:error (:status 404 :errcode "M_UNRECOGNIZED" :error "Unrecognized")))))
      (should buffer)
      (should (string-search "first" (neoment-preview-test-text buffer)))
      (should (equal (buffer-name buffer) "*neoment-preview: !r:s*")))))

(ert-deftest neoment-preview-command-loading ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/room_summary/" (neoment-preview-test-summary :world-readable t))
    (neoment-preview-room "!r:s")
    (should (neoment-test-message-p "Loading preview of !r:s..."))
    (should (neoment-preview-test-requests "/messages"))
    (should-not (neoment-preview-test-buffer))
    (should-not (neoment-preview-room-get "!r:s"))))

(ert-deftest neoment-preview-buffer-header-and-name ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (should (equal (buffer-name buffer) "*neoment-preview: Emacs*"))
      (should (eq (window-buffer (selected-window)) buffer))
      (with-current-buffer buffer
        (should (eq major-mode 'neoment-preview-mode))
        (should-not neoment--room-id)
        (should (equal (neoment-preview--header-line)
                       "Preview — not joined · Emacs - All things Emacs · j join, q close"))))
    ;; The alias names the buffer when the summary has no name.
    (kill-buffer (neoment-preview-test-buffer))
    (let ((buffer (neoment-preview-test-open
                   (neoment-preview-test-summary :alias "#e:s" :world-readable t))))
      (should (equal (buffer-name buffer) "*neoment-preview: #e:s*"))
      (with-current-buffer buffer
        (should (equal (neoment-preview--header-line)
                       "Preview — not joined · #e:s · j join, q close"))))))

(ert-deftest neoment-preview-buffer-preview-again ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (switch-to-buffer (get-buffer-create "*scratch*"))
      (setq neoment-test--requests nil)
      (neoment-preview-test-route
       "/room_summary/" (neoment-preview-test-summary :name "Emacs" :world-readable t)
       "/messages" (neoment-preview-test-page
                    "t2" (list (neoment-preview-test-message "$3" "@a:s" "third" 3000))))
      (neoment-preview-room "!r:s")
      (should (eq (neoment-preview-test-buffer) buffer))
      (should (eq (window-buffer (selected-window)) buffer))
      (should (neoment-preview-test-requests "/messages"))
      (should (string-search "third" (neoment-preview-test-text buffer))))))

(ert-deftest neoment-preview-timeline-rendering ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (with-current-buffer buffer
        (let ((text (neoment-preview-test-text buffer)))
          (should (< (string-search "first" text) (string-search "second" text))))
        ;; Point starts after the newest message.
        (should (= (window-point (get-buffer-window buffer)) (point-max)))
        (should (= (point) (point-max)))
        ;; Sender names in the margin come from the page's member events.
        (goto-char (neoment-room--message-position "$1"))
        (should (string-search "Alice" (neoment-test-display-current-line)))
        (goto-char (neoment-room--message-position "$2"))
        (should (string-search "Bob" (neoment-test-display-current-line)))
        (should-not (string-search "New messages" (buffer-string)))
        (should-not (string-search "Typing:" (buffer-string)))
        (should-not (string-search neoment-no-post-permission-message (buffer-string)))))))

;;;; Rooms that cannot be previewed

(defun neoment-preview-test-answer-question (choice &optional question)
  "Run the deferred question, answering CHOICE; return the choices offered.
QUESTION is the expected question, the default cannot-preview one when nil."
  (let (offered)
    (cl-letf (((symbol-function 'read-multiple-choice)
               (lambda (prompt choices &rest _)
                 (should (equal prompt (or question "This room can't be previewed; join it to read messages")))
                 (setq offered (mapcar #'cadr choices))
                 (assq choice choices))))
      (should (= (length neoment-preview-test--deferred) 1))
      (let ((deferred (pop neoment-preview-test--deferred)))
        (apply (car deferred) (cdr deferred))))
    offered))

(defconst neoment-preview-test--not-on-server
  "Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages"
  "Question asked when the homeserver refuses the messages of a room.")

(ert-deftest neoment-preview-cannot-preview-not-world-readable ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/room_summary/" (neoment-preview-test-summary :world-readable :false :rule "public"))
    (neoment-preview-room "!r:s" '("other.org"))
    (should-not (neoment-preview-test-requests "/messages"))
    (should-not (neoment-preview-test-buffer))
    (should (equal (neoment-preview-test-answer-question ?c) '("Join" "Cancel")))
    (should-not (neoment-preview-test-sent-p))))

(ert-deftest neoment-preview-cannot-preview-forbidden ()
  (neoment-preview-test
    (neoment-preview-test-open
     (neoment-preview-test-summary :world-readable t)
     '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
    (should-not (neoment-preview-test-buffer))
    (should-not (neoment-preview-room-get "!r:s"))
    (should (equal (neoment-preview-test-answer-question ?c neoment-preview-test--not-on-server) '("Join" "Cancel")))))

(ert-deftest neoment-preview-cannot-preview-not-found ()
  (neoment-preview-test
    (neoment-preview-test-open
     '(:error (:status 404 :errcode "M_UNRECOGNIZED" :error "x"))
     '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Unknown room")))
    (should-not (neoment-preview-test-buffer))
    (should (equal (neoment-preview-test-answer-question ?c) '("Join" "Cancel")))))

(ert-deftest neoment-preview-cannot-preview-not-found-world-readable ()
  (neoment-preview-test
    (neoment-preview-test-open
     (neoment-preview-test-summary :world-readable t)
     '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Unknown room")))
    (should-not (neoment-preview-test-buffer))
    (should (equal (neoment-preview-test-answer-question ?c neoment-preview-test--not-on-server) '("Join" "Cancel")))))

(ert-deftest neoment-preview-cannot-preview-forbidden-without-world-readable ()
  (neoment-preview-test
    (neoment-preview-test-open
     (neoment-preview-test-summary :rule "public")
     '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
    (should-not (neoment-preview-test-buffer))
    (should (equal (neoment-preview-test-answer-question ?c) '("Join" "Cancel")))))

(ert-deftest neoment-preview-cannot-preview-knock ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/room_summary/" (neoment-preview-test-summary :world-readable :false :rule "knock")
     "/knock/" '(:ok ((room_id . "!r:s"))))
    (neoment-preview-room "!r:s" '("other.org"))
    (cl-letf (((symbol-function 'read-string)
               (lambda (prompt &rest _)
                 (should (equal prompt "Reason (optional): "))
                 ""))
              ((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked twice"))))
      (should (equal (neoment-preview-test-answer-question ?k) '("Knock" "Cancel"))))
    (let ((knock (car (neoment-preview-test-requests "/knock/"))))
      (should (string-suffix-p "/knock/%21r%3As" (plist-get knock :url)))
      (should (member "other.org" (alist-get 'via (plist-get knock :query)))))))

(ert-deftest neoment-preview-cannot-preview-join ()
  (neoment-preview-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened))))
        (neoment-preview-test-route
         "/room_summary/" (neoment-preview-test-summary :world-readable :false :rule "public")
         "/join/" '(:ok ((room_id . "!r:s"))))
        (neoment-preview-room "!r:s" '("other.org"))
        (should (equal (neoment-preview-test-answer-question ?j) '("Join" "Cancel"))))
      (let ((join (car (neoment-preview-test-requests "/join/"))))
        (should (string-suffix-p "/join/%21r%3As" (plist-get join :url)))
        (should (member "other.org" (alist-get 'via (plist-get join :query)))))
      (should (equal opened '("!r:s"))))))

(ert-deftest neoment-preview-cannot-preview-cancel ()
  (neoment-preview-test
    (neoment-preview-test-route
     "/room_summary/" (neoment-preview-test-summary :world-readable :false :rule "public"))
    (neoment-preview-room "!r:s")
    (setq neoment-test--requests nil)
    (neoment-preview-test-answer-question ?c)
    (should-not neoment-test--requests)))

(defun neoment-preview-test-question-busy ()
  "Run the deferred question with the minibuffer busy; no question may be asked."
  (setq neoment-test--requests nil)
  (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window))
            ((symbol-function 'read-multiple-choice)
             (lambda (&rest _) (ert-fail "Question asked over a busy minibuffer"))))
    (should (= (length neoment-preview-test--deferred) 1))
    (let ((deferred (pop neoment-preview-test--deferred)))
      (apply (car deferred) (cdr deferred))))
  (should-not neoment-test--requests))

(ert-deftest neoment-preview-cannot-preview-minibuffer-busy ()
  ;; Not world readable: the alias names the room.
  (neoment-preview-test
    (neoment-preview-test-route
     "/room_summary/" (neoment-preview-test-summary :alias "#r:s" :world-readable :false
                                                    :rule "public"))
    (neoment-preview-room "!r:s")
    (neoment-preview-test-question-busy)
    (should (neoment-preview-test-busy-p "#r:s")))
  ;; Refused messages, no alias: the room id names it.
  (neoment-preview-test
    (neoment-preview-test-open
     (neoment-preview-test-summary :world-readable t)
     '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
    (neoment-preview-test-question-busy)
    (should (neoment-preview-test-busy-p "!r:s"))
    (should-not (neoment-preview-test-buffer))))

(ert-deftest neoment-preview-other-errors ()
  (neoment-preview-test
    (neoment-preview-test-open
     (neoment-preview-test-summary :world-readable t)
     '(:error (:status nil :error "Operation timed out")))
    (should (neoment-test-message-p "Failed to preview room !r:s: Operation timed out"))
    (should-not (neoment-preview-test-buffer))
    (should-not neoment-preview-test--deferred))
  (neoment-preview-test
    (neoment-preview-test-route
     "/directory/room/" '(:error (:status 500 :errcode "M_UNKNOWN" :error "Boom")))
    (neoment-preview-room "#a:s")
    (should (neoment-test-message-p "Failed to preview room #a:s: Boom"))
    (should-not (neoment-preview-test-buffer))))

;;;; History, reload and re-render

(ert-deftest neoment-preview-load-previous ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (with-current-buffer buffer
        (goto-char (neoment-room--message-position "$2"))
        (let ((line (neoment-test-display-current-line)))
          (setq neoment-test--requests nil)
          (neoment-preview-test-route
           "/messages" (neoment-preview-test-page
                        nil (list (neoment-preview-test-message "$0" "@a:s" "zero" 500))
                        (list (neoment-preview-test-member "@a:s" "Alice"))))
          (call-interactively (keymap-lookup neoment-preview-mode-map "P"))
          (let ((query (plist-get (car neoment-test--requests) :query)))
            (should (equal (alist-get 'from query) "t1"))
            (should (equal (alist-get 'dir query) "b")))
          ;; Point stays on the same text; the older message is above.
          (should (equal (neoment-test-display-current-line) line))
          (let ((text (neoment-preview-test-text buffer)))
            (should (< (string-search "zero" text) (string-search "first" text))))
          ;; The start of the room was reached.
          (setq neoment-test--requests nil)
          (neoment-preview-load-previous)
          (should (neoment-test-message-p "No more messages to load"))
          (should-not neoment-test--requests))))))

(ert-deftest neoment-preview-reload ()
  (neoment-preview-test
    (let* ((buffer (neoment-preview-test-open))
           (old (buffer-local-value 'neoment-preview--room buffer)))
      (setq neoment-test--requests nil)
      (neoment-preview-test-route
       "/room_summary/" (neoment-preview-test-summary :name "Emacs 2" :world-readable t)
       "/messages" (neoment-preview-test-page
                    "t9" (list (neoment-preview-test-message "$9" "@b:s" "newest" 9000))))
      (with-current-buffer buffer
        (call-interactively (keymap-lookup neoment-preview-mode-map "g")))
      (should (neoment-preview-test-requests "/room_summary/"))
      (should (neoment-preview-test-requests "/messages"))
      (let ((text (neoment-preview-test-text buffer))
            (new (buffer-local-value 'neoment-preview--room buffer)))
        (should (string-search "newest" text))
        (should-not (string-search "first" text))
        (should-not (eq new old))
        (should (eq (neoment-preview-room-get "!r:s") new))
        (should (equal (buffer-name buffer) "*neoment-preview: Emacs 2*"))))))

(ert-deftest neoment-preview-rerender-on-room-change ()
  (neoment-preview-test
    (let* ((buffer (neoment-preview-test-open))
           (room (buffer-local-value 'neoment-preview--room buffer))
           (rendered nil))
      (cl-letf (((symbol-function 'neoment-ui-schedule)
                 (lambda (b f) (push (cons b f) rendered))))
        (neoment-client-mark-room-changed "!other:s")
        (should-not rendered)
        (neoment-client-mark-room-changed "!r:s")
        (should (equal rendered (list (cons buffer #'neoment-preview--render))))
        (setq rendered nil)
        (neoment-client-mark-room-changed nil)
        (should (assq buffer rendered)))
      ;; A fetched reply quote shows after the re-render.
      (puthash "$3" (neoment-message--create
                     :id "$3" :sender "@b:s" :content "reply" :timestamp 3000
                     :replying-to (neoment-message--create :id "$q" :sender "@a:s"
                                                           :content "quoted text"
                                                           :timestamp 10))
               (neoment-room-messages room))
      (with-current-buffer buffer (neoment-preview--render))
      (should (string-search "quoted text" (neoment-preview-test-text buffer))))))

;;;; Closing and storage

(ert-deftest neoment-preview-close ()
  (neoment-preview-test
    (let* ((buffer (neoment-preview-test-open))
           (room (buffer-local-value 'neoment-preview--room buffer))
           (forgotten nil))
      (should (eq (neoment-preview-room-get "!r:s") room))
      (cl-letf (((symbol-function 'neoment-events-forget-room-replies)
                 (lambda (r) (push r forgotten))))
        (with-current-buffer buffer
          (call-interactively (keymap-lookup neoment-preview-mode-map "q"))))
      (should-not (buffer-live-p buffer))
      (should-not (neoment-preview-room-get "!r:s"))
      (should (equal forgotten (list room))))))

(ert-deftest neoment-preview-close-keeps-joined-room-replies ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open))
          (forgotten nil))
      (let ((joined (neoment-preview-test-member-of "!r:s")))
        (neoment-room-set-tracked joined t))
      (cl-letf (((symbol-function 'neoment-events-forget-room-replies)
                 (lambda (r) (push r forgotten))))
        (kill-buffer buffer))
      (should-not forgotten))))

(ert-deftest neoment-preview-not-stored ()
  (neoment-preview-test
    (let ((candidates nil))
      (cl-letf (((symbol-function 'neoment-notify-add-candidate)
                 (lambda (_room message) (push message candidates))))
        (let ((buffer (neoment-preview-test-open)))
          ;; During the preview.
          (should-not (neoment-has-room "!r:s"))
          (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))
          (should-not (string-search "!r:s" (neoment-json-encode (neoment-storage-cache-json))))
          (should-not (string-search "Emacs" (substring-no-properties
                                              (neoment-rooms-render :width 40))))
          (should-not (string-search "!r:s" (substring-no-properties
                                             (neoment-rooms-render :width 40))))
          (kill-buffer buffer))
        ;; After closing.
        (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))
        (should (zerop (hash-table-count (neoment-client-preview-rooms neoment--client))))
        (should-not (neoment-has-invited-room "!r:s"))
        (should-not candidates)))))

;;;; Nothing is sent

(ert-deftest neoment-preview-sends-nothing ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open
                   nil (neoment-preview-test-page
                        "t1"
                        (list (neoment-test-event
                               "m.reaction" :id "$r" :sender "@b:s" :ts 3000
                               :content '((m.relates_to . ((rel_type . "m.annotation")
                                                           (event_id . "$1")
                                                           (key . "👍")))))
                              (neoment-preview-test-message "$1" "@a:s" "first" 1000))))))
      ;; Opening, selecting, re-rendering.
      (select-window (get-buffer-window buffer))
      (neoment-room--on-window-change)
      (with-current-buffer buffer
        (neoment-preview--render)
        (run-hook-with-args 'window-buffer-change-functions (selected-window))
        ;; RET on a reaction bubble.
        (goto-char (point-min))
        (should (text-property-search-forward 'neoment-reaction nil
                                              (lambda (_ v) v)))
        (backward-char 1)
        (should (get-text-property (point) 'neoment-reaction))
        (let ((command (key-binding (kbd "RET"))))
          (should-not (eq command 'neoment-room-toggle-reaction-at-point)))
        ;; Unbound send keys.
        (dolist (key '("RET" "r" "e" "a" "d" "m"))
          (should-not (eq (keymap-lookup neoment-preview-mode-map key)
                          (keymap-lookup neoment-room-mode-map key))))
        ;; Each send command by name.
        (neoment-preview-test-run-send-commands))
      (should-not (neoment-preview-test-sent-p))
      (should-not (seq-some (lambda (b) (eq (buffer-local-value 'major-mode b)
                                            'neoment-compose-mode))
                            (buffer-list))))))

;;;; Join from the preview

(ert-deftest neoment-preview-join ()
  (neoment-preview-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened))))
        (let ((buffer (neoment-preview-test-open nil nil '("other.org"))))
          (neoment-preview-test-route "/join/" '(:ok ((room_id . "!r:s"))))
          (cl-letf (((symbol-function 'read-multiple-choice)
                     (lambda (prompt &rest _)
                       (should (equal prompt "Do you want to join this room?"))
                       '(?j "Join"))))
            (with-current-buffer buffer
              (call-interactively (keymap-lookup neoment-preview-mode-map "j"))))
          (let ((join (car (neoment-preview-test-requests "/join/"))))
            (should (member "other.org" (alist-get 'via (plist-get join :query)))))
          (should-not (buffer-live-p buffer))
          (should (equal opened '("!r:s"))))))))

(ert-deftest neoment-preview-join-minibuffer-busy ()
  (neoment-preview-test
    (let (opened)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                ((symbol-function 'neoment-space-open) (lambda (id) (push id opened))))
        (let ((buffer (neoment-preview-test-open)))
          (neoment-preview-test-route "/join/" '(:ok ((room_id . "!r:s"))))
          (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?j "Join")))
                    ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
            (with-current-buffer buffer (neoment-preview-join)))
          (should-not (buffer-live-p buffer))
          (should-not opened)
          (should (neoment-test-message-p
                   "Emacs not opened: minibuffer is busy; open it from the room list")))))))

(ert-deftest neoment-preview-join-cancel-and-failure ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (setq neoment-test--requests nil)
      (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?c "Cancel"))))
        (with-current-buffer buffer (neoment-preview-join)))
      (should-not neoment-test--requests)
      (should (buffer-live-p buffer))
      (neoment-preview-test-route
       "/join/" '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
      (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?j "Join"))))
        (with-current-buffer buffer (neoment-preview-join)))
      (should (neoment-test-message-p "Error joining room: Forbidden"))
      (should (buffer-live-p buffer)))))

(ert-deftest neoment-preview-join-rules ()
  (neoment-preview-test
    ;; Knock room: knock offered with the alias.
    (let ((buffer (neoment-preview-test-open
                   (neoment-preview-test-summary :name "K" :alias "#k:s"
                                                 :world-readable t :rule "knock"))))
      (neoment-preview-test-route "/knock/" '(:ok ((room_id . "!r:s"))))
      (cl-letf (((symbol-function 'y-or-n-p)
                 (lambda (prompt)
                   (should (equal prompt "This room requires knocking. Knock? "))
                   t))
                ((symbol-function 'read-string) (lambda (&rest _) "")))
        (with-current-buffer buffer (neoment-preview-join)))
      (should (string-suffix-p "/knock/%23k%3As"
                               (plist-get (car (neoment-preview-test-requests "/knock/"))
                                          :url)))
      (kill-buffer buffer)
      (remhash "!r:s" (neoment-client-knocked-rooms neoment--client)))
    ;; Knock restricted: join, then the knock offer on M_FORBIDDEN.
    (let ((buffer (neoment-preview-test-open
                   (neoment-preview-test-summary :name "KR" :world-readable t
                                                 :rule "knock_restricted")))
          (offered nil))
      (neoment-preview-test-route
       "/join/" '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Forbidden")))
      (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) '(?j "Join")))
                ((symbol-function 'neoment-room--offer-knock)
                 (lambda (target &rest _) (push target offered))))
        (with-current-buffer buffer (neoment-preview-join)))
      (should (equal offered '("!r:s")))
      (should (buffer-live-p buffer)))))

(ert-deftest neoment-preview-join-already-joined ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open))
          opened)
      (neoment-preview-test-member-of "!r:s")
      (setq neoment-test--requests nil)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened)))
                ((symbol-function 'read-multiple-choice) (lambda (&rest _) (error "Asked"))))
        (with-current-buffer buffer (neoment-preview-join)))
      (should (equal opened '("!r:s")))
      (should-not (neoment-preview-test-requests "/join/"))
      (should-not (buffer-live-p buffer)))))

;;;; Review fixes

(ert-deftest neoment-preview-reload-keeps-new-reply-quotes ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open))
          (forgotten nil))
      (neoment-preview-test-route
       "/room_summary/" (neoment-preview-test-summary :name "Emacs" :world-readable t)
       "/messages" (neoment-preview-test-page "t9"))
      (cl-letf* ((forget (symbol-function 'neoment-events-forget-room-replies))
                 ((symbol-function 'neoment-events-forget-room-replies)
                  (lambda (room)
                    (push room forgotten)
                    (funcall forget room))))
        (with-current-buffer buffer (neoment-preview-reload)))
      ;; Only the old struct, before the fetch; never the new page's.
      (should (equal (length forgotten) 1))
      (should-not (memq (buffer-local-value 'neoment-preview--room buffer) forgotten))
      ;; A quote cached by the new page survives the replacement.
      (puthash "!r:s $q" (list :message 'quote) neoment-events--reply-cache)
      (neoment-preview-test-route
       "/room_summary/" (neoment-preview-test-summary :name "Emacs" :world-readable t)
       "/messages" (lambda (_)
                     (puthash "!r:s $q2" (list :message 'quote2)
                              neoment-events--reply-cache)
                     (neoment-preview-test-page "t10")))
      (with-current-buffer buffer (neoment-preview-reload))
      (should (gethash "!r:s $q2" neoment-events--reply-cache)))))

(ert-deftest neoment-preview-read-receipts-in-preview ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (with-current-buffer buffer
        (goto-char (neoment-room--message-position "$2"))
        (let ((err (should-error (neoment-room-show-read-receipts) :type 'user-error)))
          (should (equal (cadr err) "Not in a room buffer"))))
      (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))
      (should-not (get-buffer "*neoment-read-receipts*")))))

(ert-deftest neoment-preview-room-load-previous-outside-room-buffer ()
  (neoment-preview-test
    (let ((buffer (neoment-preview-test-open)))
      (setq neoment-test--requests nil)
      (with-current-buffer buffer
        (let ((err (should-error (call-interactively #'neoment-room-load-previous)
                                 :type 'user-error)))
          (should (equal (cadr err) "Not in a room buffer"))))
      (should-not neoment-test--requests)
      (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))
      ;; The preview's own P still loads.
      (neoment-preview-test-route "/messages" (neoment-preview-test-page nil))
      (with-current-buffer buffer
        (call-interactively (keymap-lookup neoment-preview-mode-map "P")))
      (should (neoment-preview-test-requests "/messages")))))

(ert-deftest neoment-preview-concurrent-previews-share-buffer ()
  (neoment-preview-test
    (let ((pending nil))
      (neoment-preview-test-route
       "/room_summary/" (neoment-preview-test-summary :name "Emacs" :world-readable t)
       "/messages" (lambda (args) (push args pending) 'pending))
      ;; Twice before any page arrives: no buffer yet to reuse.
      (neoment-preview-room "!r:s")
      (neoment-preview-room "!r:s")
      (should (= (length pending) 2))
      (dolist (args pending)
        (funcall (plist-get args :callback) (neoment-preview-test-page "t1")))
      (let ((buffers (neoment-preview--buffers "!r:s")))
        (should (= (length buffers) 1))
        (should (eq (neoment-preview-room-get "!r:s")
                    (buffer-local-value 'neoment-preview--room (car buffers))))))))

(ert-deftest neoment-preview-member-name-falls-through-joined-room ()
  (neoment-preview-test
    (let ((room (neoment-room--create :id "!p:s" :name "P" :is-tracked t)))
      (neoment-room-set-member-name room "@a:s" "Alice" 1)
      (neoment-client-add-preview-room room)
      ;; A joined room of the same id that does not name @a:s.
      (neoment-get-room "!p:s")
      (should (equal (neoment--room-member-name "@a:s" "!p:s") "Alice"))
      (should (equal (neoment-display-name "@a:s" "!p:s") "Alice")))))

(ert-deftest neoment-preview-cannot-preview-join-invited ()
  (neoment-preview-test
    (let (opened)
      (puthash "!r:s" (neoment-invited-room--create :id "!r:s")
               (neoment-client-invited-rooms neoment--client))
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened))))
        (neoment-preview-test-route
         "/room_summary/" (neoment-preview-test-summary :world-readable :false :rule "invite")
         "/join/" '(:ok ((room_id . "!r:s"))))
        (neoment-preview-room "!r:s" '("other.org"))
        ;; Join is answered once: the invite is not asked about again.
        (should (equal (neoment-preview-test-answer-question ?j) '("Join" "Cancel"))))
      (should (neoment-preview-test-requests "/join/"))
      (should (equal opened '("!r:s"))))))

(provide 'neoment-preview-test)
;;; neoment-preview-test.el ends here
