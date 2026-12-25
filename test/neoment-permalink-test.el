;;; neoment-permalink-test.el --- Tests for Matrix permalinks  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issue #321: matrix.to links and `matrix:' URIs to rooms and messages
;; open in Neoment.

;;; Code:

(require 'test-helper)
(require 'neoment-permalink)
(require 'neoment-sync)

(defmacro neoment-permalink-test (&rest body)
  "Run BODY with a client that joined !r:s (alias #dev:s), and no network.
Requests are answered by `handler', a function of the request that
returns `pending' by default.  `went' records the calls of
`neoment-room-goto-event' and `opened' those of
`neoment-rooms-open-room'."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-sync-after-functions nil)
             (neoment-client-room-changed-functions nil)
             (handler (lambda (_) 'pending))
             (went nil)
             (opened nil))
         (neoment-test-new-client)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-aliases room) '("#dev:s"))
           (puthash "@me:s" t (neoment-room-members room)))
         (neoment-test-with-http (lambda (args) (funcall handler args))
           (cl-letf (((symbol-function 'neoment-room-goto-event)
                      (lambda (&rest args) (push args went)))
                     ((symbol-function 'neoment-room--goto-event)
                      (lambda (room-id id &rest _) (push (list room-id id) went)))
                     ((symbol-function 'neoment-rooms-open-room)
                      (lambda (&rest args) (push args opened))))
             ,@body))))))

;;;; Parsing

(ert-deftest neoment-permalink-matrix-to ()
  (should (equal (neoment-permalink-parse
                  "https://matrix.to/#/!abc%3Aexample.org/%24ev1?via=example.org&via=other.net")
                 '(:room "!abc:example.org" :event "$ev1"
                   :via ("example.org" "other.net"))))
  (should (equal (neoment-permalink-parse "https://matrix.to/#/%23dev%3Aexample.org")
                 '(:room "#dev:example.org" :event nil :via nil)))
  (should (equal (neoment-permalink-parse "http://matrix.to/#/!abc:s/$ev1")
                 '(:room "!abc:s" :event "$ev1" :via nil)))
  (should (equal (neoment-permalink-parse "https://matrix.to/#/#dev:s?via=s&other=1")
                 '(:room "#dev:s" :event nil :via ("s"))))
  ;; A room id without a server part, as in recent room versions.
  (should (equal (neoment-permalink-parse "https://matrix.to/#/!abcdef/$ev1")
                 '(:room "!abcdef" :event "$ev1" :via nil)))
  ;; A standard base64 event id holds an encoded slash.
  (should (equal (neoment-permalink-parse "https://matrix.to/#/!r:s/$abc%2Fdef")
                 '(:room "!r:s" :event "$abc/def" :via nil))))

(ert-deftest neoment-permalink-matrix-uri ()
  (should (equal (neoment-permalink-parse
                  "matrix:roomid/abc:example.org/e/ev1?via=example.org&action=join")
                 '(:room "!abc:example.org" :event "$ev1" :via ("example.org"))))
  (should (equal (neoment-permalink-parse "matrix:r/dev:example.org")
                 '(:room "#dev:example.org" :event nil :via nil)))
  (should (equal (neoment-permalink-parse "matrix:r/dev:s/e/ev2")
                 '(:room "#dev:s" :event "$ev2" :via nil)))
  (should (equal (neoment-permalink-parse "matrix:roomid/abc%3As")
                 '(:room "!abc:s" :event nil :via nil))))

(ert-deftest neoment-permalink-not-permalinks ()
  (dolist (url '("https://matrix.to/#/@alice:example.org"
                 "matrix:u/alice:example.org"
                 "https://example.org/#/!abc:example.org"
                 "https://matrix.to/#/"
                 "https://matrix.to/#/!"
                 "https://matrix.to/#/#nohost"
                 "https://matrix.to/#/!abc:s/notanevent"
                 "matrix:roomid/"
                 "matrix:roomid/abc:s/x/ev"
                 "matrix:r/dev:s/e/"
                 "garbage"
                 ""))
    (ert-info (url)
      (should-not (neoment-permalink-parse url))))
  (should-not (neoment-permalink-parse nil)))

;;;; Opening

(ert-deftest neoment-permalink-joined-room ()
  (neoment-permalink-test
    ;; By id, with an event.
    (should (neoment-permalink-open "https://matrix.to/#/!r:s/$ev1"))
    (should (equal went '(("!r:s" "$ev1"))))
    ;; By a known alias, with no event: only the room opens.
    (setq went nil)
    (should (neoment-permalink-open "https://matrix.to/#/%23dev%3As"))
    (should-not went)
    (should (equal opened '(("!r:s"))))
    (should-not neoment-test--requests)
    ;; Not a permalink.
    (should-not (neoment-permalink-open "https://example.org"))))

(ert-deftest neoment-permalink-resolved-alias ()
  ;; An alias the user does not know resolves to a joined room.
  (neoment-permalink-test
    (setq handler (lambda (args)
                    (if (string-search "/directory/room/" (plist-get args :url))
                        '(:ok ((room_id . "!r:s") (servers . ("s"))))
                      'pending)))
    (neoment-permalink-open "https://matrix.to/#/%23other%3As/%24ev1")
    (should (string-suffix-p "/directory/room/%23other%3As"
                             (plist-get (car neoment-test--requests) :url)))
    (should (equal went '(("!r:s" "$ev1")))))
  ;; Resolving fails.
  (neoment-permalink-test
    (setq handler (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND"
                                        :error "Room alias not found"))))
    (neoment-permalink-open "https://matrix.to/#/%23other%3As")
    (should (neoment-test-message-p "Could not resolve #other:s: Room alias not found"))
    (should-not went)))

(ert-deftest neoment-permalink-room-not-joined ()
  ;; Join through the link's servers, then go to the event once the
  ;; room exists.
  (neoment-permalink-test
    (setq handler (lambda (args)
                    (if (string-search "/join/" (plist-get args :url))
                        '(:ok ((room_id . "!new:s")))
                      'pending)))
    (let (asked)
      (cl-letf (((symbol-function 'read-multiple-choice)
                 (lambda (prompt choices &rest _) (setq asked (cons prompt choices))
                   (assq ?j choices))))
        (neoment-permalink-open "https://matrix.to/#/!new:s/$ev1?via=example.org"))
      (should (equal (car asked) "Do you want to join this room?"))
      (should (equal (mapcar #'car (cdr asked)) '(?j ?c))))
    (let ((request (car neoment-test--requests)))
      (should (string-suffix-p "/join/%21new%3As" (plist-get request :url)))
      (should (member "example.org" (alist-get 'via (plist-get request :query)))))
    ;; Not in the client yet: it waits for the sync that adds it.
    (should-not went)
    (run-hook-with-args 'neoment-sync-after-functions nil)
    (should-not went)
    (neoment-get-room "!new:s")
    (run-hook-with-args 'neoment-sync-after-functions '("!new:s"))
    (should (equal went '(("!new:s" "$ev1"))))
    (should-not neoment-sync-after-functions))
  ;; Cancel sends nothing.
  (neoment-permalink-test
    (cl-letf (((symbol-function 'read-multiple-choice)
               (lambda (_prompt choices &rest _) (assq ?c choices))))
      (neoment-permalink-open "https://matrix.to/#/!new:s/$ev1?via=example.org"))
    (should-not neoment-test--requests)
    (should-not went)
    (should-not opened)))

(ert-deftest neoment-permalink-open-command ()
  ;; A pasted link.
  (neoment-permalink-test
    (with-temp-buffer
      (cl-letf (((symbol-function 'read-string)
                 (lambda (&rest _) "https://matrix.to/#/!r:s/$ev1")))
        (call-interactively #'neoment-open-permalink)))
    (should (equal went '(("!r:s" "$ev1")))))
  ;; The default is the `matrix:' URI at point.
  (neoment-permalink-test
    (with-temp-buffer
      (insert "see matrix:roomid/r:s/e/ev1 there")
      (goto-char (point-min))
      (search-forward "roomid")
      (let (default)
        (cl-letf (((symbol-function 'read-string)
                   (lambda (_prompt _initial _history def &rest _) (setq default def) def)))
          (call-interactively #'neoment-open-permalink))
        (should (equal default "matrix:roomid/r:s/e/ev1"))))
    (should (equal went '(("!r:s" "$ev1")))))
  ;; The link at point in a room buffer.
  (neoment-permalink-test
    (with-temp-buffer
      (insert (propertize "link" 'neoment-link "https://matrix.to/#/!r:s"))
      (goto-char (point-min))
      (should (equal (neoment-permalink--default) "https://matrix.to/#/!r:s"))))
  ;; Not a permalink.
  (neoment-permalink-test
    (neoment-open-permalink "https://example.org")
    (should (neoment-test-message-p "Not a Matrix room or message link"))
    ;; It opens in Neoment whatever the option says.
    (let ((neoment-open-permalinks-in-emacs nil))
      (neoment-open-permalink "https://matrix.to/#/!r:s/$ev1"))
    (should (equal went '(("!r:s" "$ev1")))))
  ;; Not logged in.
  (neoment-permalink-test
    (let ((neoment--client nil))
      (neoment-open-permalink "https://matrix.to/#/!r:s/$ev1"))
    (should (neoment-test-message-p "Not logged in"))
    (should-not went)))

(provide 'neoment-permalink-test)
;;; neoment-permalink-test.el ends here
