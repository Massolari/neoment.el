;;; neoment-image-packs-test.el --- Tests for image packs  -*- lexical-binding: t; -*-

;;; Commentary:

;; MSC2545 image packs: storage on the client and rooms, parsing into
;; sticker candidates, labels and fetching unknown room packs.

;;; Code:

(require 'test-helper)
(require 'neoment-image-packs)
(require 'neoment-events)

(defmacro neoment-image-packs-test (&rest body)
  "Run BODY with a fresh client, room `room' (!r:s, \"dev\") and no network.
Any request fails the test unless BODY installs its own handler."
  (declare (indent 0))
  `(neoment-test-with-messages
     (let ((neoment--client nil))
       (neoment-test-new-client)
       (let ((room (neoment-get-room "!r:s")))
         (setf (neoment-room-name room) "dev")
         (neoment-test-with-http (lambda (args) (error "Unexpected request %S" args))
           ,@body)))))

(defun neoment-image-packs-test-pack (images &optional pack)
  "Return a parsed pack content with IMAGES and the `pack' object PACK.
IMAGES is a list of (SHORTCODE . IMAGE-ALIST); a missing `url' is
filled in as mxc://s/SHORTCODE."
  `(,@(and pack `((pack . ,pack)))
    (images . ,(mapcar (lambda (image)
                         (cons (intern (car image))
                               (if (assq 'url (cdr image))
                                   (cdr image)
                                 (cons (cons 'url (concat "mxc://s/" (car image)))
                                       (cdr image)))))
                       images))))

(defun neoment-image-packs-test-labels (&optional room-id)
  "Return the candidate labels of ROOM-ID (default !r:s)."
  (mapcar #'car (neoment-image-packs-stickers (or room-id "!r:s"))))

(defun neoment-image-packs-test-room-pack (room key content &optional id)
  "Apply a live `im.ponies.room_emotes' with state KEY and CONTENT to ROOM."
  (neoment-events-handle room (neoment-test-event "im.ponies.room_emotes"
                                                  :id (or id (format "$p%s" key))
                                                  :state-key key :content content)))

;;;; Storage

(ert-deftest neoment-image-packs-default-state ()
  (neoment-image-packs-test
    (should-not (neoment-client-image-pack-data-known-p))
    (should (eq (neoment-client-user-image-packs neoment--client) 'unknown))
    ;; A new room has no packs, and they are known.
    (should (null (neoment-room-image-packs room)))
    (should (neoment-room-image-packs-known-p room))
    (neoment-client-set-image-pack-data "im.ponies.user_emotes" '((images)))
    (should (neoment-client-image-pack-data-known-p "im.ponies.user_emotes"))
    (should-not (neoment-client-image-pack-data-known-p "im.ponies.emote_rooms"))
    (should-not (neoment-client-image-pack-data-known-p))
    (neoment-client-set-image-pack-data "im.ponies.emote_rooms" "junk")
    (should (neoment-client-image-pack-data-known-p))
    (should-not (neoment-client-image-pack-data "im.ponies.emote_rooms"))
    ;; A reset client has the user packs unknown.
    (neoment-client-reset "https://hs.example")
    (should-not (neoment-client-image-pack-data-known-p))
    (should (eq (neoment-client-user-image-packs neoment--client) 'unknown))))

;;;; Usage and malformed images

(ert-deftest neoment-image-packs-usage-rule ()
  (neoment-image-packs-test
    (dolist (case `(;; Pack for emoticons only.
                    (((pack . ((usage . ("emoticon"))))) nil nil)
                    ;; Image usage overrides the pack.
                    (((pack . ((usage . ("emoticon"))))) (("sticker")) t)
                    ;; No usage anywhere.
                    (nil nil t)
                    ;; A usage that is not a list counts as absent.
                    (((pack . ((usage . ("emoticon"))))) ("sticker") nil)
                    ;; An empty pack usage counts as absent.
                    (((pack . ((usage))))  nil t)))
      (pcase-let ((`(,pack ,usage ,expected) case))
        (neoment-client-set-image-pack-data
         "im.ponies.user_emotes"
         (neoment-image-packs-test-pack
          `(("a" ,@(and usage `((usage . ,(car usage))))))
          (alist-get 'pack pack)))
        (ert-info ((format "%S" case))
          (should (equal (neoment-image-packs-test-labels)
                         (and expected '("a")))))))))

(ert-deftest neoment-image-packs-malformed-images ()
  (neoment-image-packs-test
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes"
     (neoment-image-packs-test-pack '(("a" (url . "https://e.org/a.png"))
                                      ("c" (url . 5))
                                      ("b"))))
    (should (equal (neoment-image-packs-test-labels) '("b")))
    ;; `images' as a list gives nothing and no error.
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes" '((images . ("a" "b"))))
    (should-not (neoment-image-packs-test-labels))
    ;; Images that are not objects are skipped.
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes" '((images . ((a . "x") (b . ((url . "mxc://s/b")))))))
    (should (equal (neoment-image-packs-test-labels) '("b")))))

;;;; Candidates

(ert-deftest neoment-image-packs-candidate-order ()
  (neoment-image-packs-test
    (let ((other (neoment-get-room "!o:s")))
      (neoment-client-set-image-pack-data
       "im.ponies.user_emotes" (neoment-image-packs-test-pack '(("a"))))
      (neoment-image-packs-test-room-pack room "cats"
                                          (neoment-image-packs-test-pack '(("b"))))
      (neoment-image-packs-test-room-pack other ""
                                          (neoment-image-packs-test-pack '(("c"))))
      (neoment-client-set-image-pack-data
       "im.ponies.emote_rooms"
       '((rooms . ((!o:s . ((## . nil)))
                   ;; The current room's pack, listed again.
                   (!r:s . ((cats . nil)))
                   ;; A room not joined: no candidates and no request.
                   (!x:s . ((dogs . nil)))))))
      (should (equal (neoment-image-packs-test-labels) '("a" "b" "c")))
      (let ((sticker (cdr (assoc "b" (neoment-image-packs-stickers "!r:s")))))
        (should (equal (plist-get sticker :url) "mxc://s/b"))
        (should (equal (plist-get sticker :shortcode) "b"))
        (should (equal (plist-get sticker :pack-name) "cats")))
      ;; The unnamed pack of another room is named after the room.
      (should (equal (plist-get (cdr (assoc "c" (neoment-image-packs-stickers "!r:s")))
                                :pack-name)
                     (neoment-room-display-name "!o:s")))
      ;; An unknown room gives nothing.
      (setf (neoment-room-image-packs other) 'unknown)
      (should (equal (neoment-image-packs-test-labels) '("a" "b")))
      (should (equal (neoment-image-packs-rooms-to-fetch "!r:s") '("!o:s"))))))

(ert-deftest neoment-image-packs-labels ()
  (neoment-image-packs-test
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes" (neoment-image-packs-test-pack '(("hi") ("wave"))))
    (neoment-image-packs-test-room-pack
     room "c" (neoment-image-packs-test-pack '(("hi")) '((display_name . "Cats"))))
    (should (equal (neoment-image-packs-test-labels)
                   '("hi (Your pack)" "wave" "hi (Cats)")))
    ;; The same shortcode and pack name twice: a number is added.
    (neoment-image-packs-test-room-pack
     room "d" (neoment-image-packs-test-pack '(("hi")) '((display_name . "Cats"))))
    (should (equal (neoment-image-packs-test-labels)
                   '("hi (Your pack)" "wave" "hi (Cats)" "hi (Cats) <2>")))
    ;; Control characters become spaces.
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes" (neoment-image-packs-test-pack '(("a\nb" (url . "mxc://s/ab")))))
    (should (member "a b" (neoment-image-packs-test-labels)))))

(ert-deftest neoment-image-packs-annotation ()
  (neoment-image-packs-test
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes"
     (neoment-image-packs-test-pack '(("wave")) '((display_name . "Greetings"))))
    (let* ((candidates (neoment-image-packs-stickers "!r:s"))
           (table (neoment-image-packs-completion-table candidates))
           (metadata (funcall table "" nil 'metadata))
           (annotate (alist-get 'annotation-function (cdr metadata))))
      (should (eq (alist-get 'category (cdr metadata)) 'neoment-sticker))
      (should (string-search "Greetings" (funcall annotate "wave")))
      (should (equal (all-completions "w" table) '("wave"))))))

;;;; Fetching unknown room packs

(ert-deftest neoment-image-packs-ensure-rooms ()
  ;; Nothing unknown: no request, the callback runs at once.
  (neoment-image-packs-test
    (let ((called 0))
      (neoment-image-packs-ensure-rooms '("!r:s" "!x:s") (lambda () (cl-incf called)))
      (should (= called 1))))
  ;; An unknown room is fetched and its packs applied.
  (neoment-image-packs-test
    (setf (neoment-room-image-packs room) 'unknown)
    (let ((called 0))
      (neoment-test-with-http
          (lambda (_)
            `(:ok (((type . "m.room.name") (state_key . "") (content . ((name . "dev"))))
                   ((type . "im.ponies.room_emotes") (state_key . "cats")
                    (event_id . "$p")
                    (content . ,(neoment-image-packs-test-pack '(("cat"))))))))
        (neoment-image-packs-ensure-rooms '("!r:s") (lambda () (cl-incf called)))
        (should (equal (neoment-test-request-urls)
                       '("https://hs.example/_matrix/client/v3/rooms/%21r%3As/state")))
        (should (= called 1))
        (should (neoment-room-image-packs-known-p room))
        (should (equal (neoment-image-packs-test-labels) '("cat"))))))
  ;; No packs in the state: known and empty.
  (neoment-image-packs-test
    (setf (neoment-room-image-packs room) 'unknown)
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-image-packs-ensure-rooms '("!r:s") #'ignore)
      (should (neoment-room-image-packs-known-p room))
      (should-not (neoment-room-image-packs room))))
  ;; A failure leaves the room unknown and still calls back once.
  (neoment-image-packs-test
    (setf (neoment-room-image-packs room) 'unknown)
    (let ((other (neoment-get-room "!o:s"))
          (called 0))
      (setf (neoment-room-image-packs other) 'unknown)
      (neoment-test-with-http
          (lambda (args)
            (if (string-search "%21o%3As" (plist-get args :url))
                `(:ok (((type . "im.ponies.room_emotes") (state_key . "")
                        (event_id . "$o")
                        (content . ,(neoment-image-packs-test-pack '(("c")))))))
              '(:error (:status 500 :error "Boom"))))
        (neoment-image-packs-ensure-rooms '("!r:s" "!o:s") (lambda () (cl-incf called)))
        (should (= called 1))
        (should-not (neoment-room-image-packs-known-p room))
        (should (neoment-room-image-packs-known-p other))))))

(ert-deftest neoment-image-packs-live-events-during-fetch ()
  ;; Live pack events and redactions that arrive while the state fetch
  ;; is in flight apply on top of the older fetched state.
  (neoment-image-packs-test
    (setf (neoment-room-image-packs room) 'unknown)
    (let ((answer nil)
          (called 0))
      (cl-letf (((symbol-function 'neoment-api-request)
                 (lambda (&rest args) (setq answer (plist-get args :callback)))))
        (neoment-image-packs-ensure-rooms '("!r:s") (lambda () (cl-incf called))))
      ;; In flight: the live events change nothing yet.
      (neoment-image-packs-test-room-pack
       room "cats" (neoment-image-packs-test-pack '(("newcat"))) "$new")
      (neoment-image-packs-test-room-pack
       room "dogs" (neoment-image-packs-test-pack '(("dog"))) "$dog")
      (neoment-events-handle room (neoment-test-event
                                   "m.room.redaction" :id "$r"
                                   :content '((redacts . "$old-owl"))))
      (should-not (neoment-room-image-packs-known-p room))
      (funcall answer
               `(:ok (((type . "im.ponies.room_emotes") (state_key . "cats")
                       (event_id . "$old")
                       (content . ,(neoment-image-packs-test-pack '(("oldcat")))))
                      ((type . "im.ponies.room_emotes") (state_key . "owls")
                       (event_id . "$old-owl")
                       (content . ,(neoment-image-packs-test-pack '(("owl"))))))))
      (should (= called 1))
      (should (equal (neoment-image-packs-test-labels) '("newcat" "dog")))
      (should (equal (plist-get (cdr (assoc "cats" (neoment-room-image-packs room)))
                                :event-id)
                     "$new"))
      ;; Once landed, live events apply directly and nothing is kept.
      (should-not (neoment-events-room-pack-fetch-end room))))
  ;; A failed fetch drops what was kept; the room stays unknown.
  (neoment-image-packs-test
    (setf (neoment-room-image-packs room) 'unknown)
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "Boom")))
      (neoment-image-packs-ensure-rooms '("!r:s") #'ignore))
    (neoment-image-packs-test-room-pack
     room "cats" (neoment-image-packs-test-pack '(("cat"))))
    (should-not (neoment-room-image-packs-known-p room))
    (should-not (neoment-events-room-pack-fetch-end room))))

(ert-deftest neoment-image-packs-blank-shortcode ()
  ;; A shortcode blank once cleaned is not a candidate, so an empty
  ;; answer cannot pick it.
  (neoment-image-packs-test
    (neoment-client-set-image-pack-data
     "im.ponies.user_emotes"
     (neoment-image-packs-test-pack '(("" (url . "mxc://s/e"))
                                      (" " (url . "mxc://s/s"))
                                      ("\n\t" (url . "mxc://s/n"))
                                      ("ok"))))
    (should (equal (neoment-image-packs-test-labels) '("ok")))))

(provide 'neoment-image-packs-test)
;;; neoment-image-packs-test.el ends here
