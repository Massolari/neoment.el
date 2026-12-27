;;; neoment.el --- A Matrix client  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Douglas M.

;; Author: Douglas M.
;; Maintainer: Douglas M.
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: comm
;; URL: https://github.com/Massolari/neoment.el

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

;; Neoment is a Matrix client.  Run `M-x neoment' to log in, or to
;; toggle the room list when already logged in.

;;; Code:

(require 'transient)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-notify)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-crypto)
(require 'neoment-crypto-install)
(require 'neoment-decrypt)
(require 'neoment-encrypt)
(require 'neoment-storage)
(require 'neoment-echo)
(require 'neoment-events)
(require 'neoment-sync)
(require 'neoment-auth)
(require 'neoment-rooms)
(require 'neoment-room)
(require 'neoment-compose)
(require 'neoment-emoji)
(require 'neoment-media)
(require 'neoment-player)
(require 'neoment-space)
(require 'neoment-create)
(require 'neoment-room-directory)
(require 'neoment-left-rooms)
(require 'neoment-search)
(require 'neoment-permalink)
(require 'neoment-preview)
(require 'neoment-room-info)
(require 'neoment-moderation)
(require 'neoment-notification-settings)
(require 'neoment-profile)
(require 'neoment-token)
(require 'neoment-oauth)
(require 'neoment-sso)
(require 'neoment-uia)
(require 'neoment-devices)
(require 'neoment-account)

;;;; Wiring

(defun neoment--after-sync (room-ids)
  "Re-render the room list and the open buffers of ROOM-IDS.
The room information buffers of ROOM-IDS re-render too."
  (neoment-rooms-schedule-refresh)
  (dolist (room-id room-ids)
    (neoment-room-refresh room-id)
    (neoment-room-info-refresh room-id)))

(defun neoment--room-changed (room-id)
  "Re-render the buffers of ROOM-ID, or of every room when nil.
Their room information buffers re-render too."
  (if room-id
      (progn (neoment-room-refresh room-id)
             (neoment-rooms-schedule-refresh))
    (neoment-room-refresh-all))
  (neoment-room-info-schedule-refresh room-id))

(defun neoment--current-room ()
  "Return the room id shown in the selected window, or nil."
  (buffer-local-value 'neoment--room-id (window-buffer (selected-window))))

(add-hook 'neoment-sync-after-functions #'neoment--after-sync)
(add-hook 'neoment-client-room-changed-functions #'neoment--room-changed)
(setq neoment-notify--current-room-function #'neoment--current-room)

(defvar neoment--initialized nil
  "Non-nil once `neoment--init' ran.")

(defun neoment--init ()
  "Set up faces, validate options and track focus, once."
  (unless neoment--initialized
    (setq neoment--initialized t)
    (neoment-faces-setup)
    (neoment-config-validate)
    (neoment-notify-start-focus-tracking)))

;;;; Quit

(defconst neoment--buffer-modes
  '(neoment-room-mode neoment-space-mode neoment-room-info-mode neoment-rooms-mode
    neoment-compose-mode neoment-notification-settings-mode
    neoment-room-directory-mode neoment-room-directory-details-mode
    neoment-preview-mode neoment-profile-mode neoment-devices-mode
    neoment-account-emails-mode neoment-search-mode neoment-left-rooms-mode)
  "Major modes of the buffers `neoment-quit' kills.")

(defun neoment--neoment-buffer-p (buffer)
  "Return non-nil when BUFFER is a Neoment buffer."
  (with-current-buffer buffer
    (or (apply #'derived-mode-p neoment--buffer-modes)
        neoment-room--event-buffer-p)))

;;;###autoload
(defun neoment-quit ()
  "Stop Neoment and kill its buffers, keeping the saved session.
Sync stops, every request in flight and every connection to the
homeserver is ended (their results are discarded), a pending login
\(SSO listener or OAuth polling) is cancelled, the audio player is
stopped, timers and helper processes, the encryption helper included,
are removed, and every Neoment buffer is killed without confirmation,
even a compose buffer with unsent text.  A message, upload or other
change still being sent is aborted and may or may not have reached the
server; a message that failed to send is discarded.  Run `neoment' to
start again."
  (interactive)
  (neoment-sync-stop t)
  (neoment-http-shutdown)
  (neoment-auth-cancel-pending)
  (neoment-ui-cancel-timer)
  ;; Before `neoment-media-shutdown', which would kill the player's
  ;; processes by name and leave the rest of its state behind.
  (neoment-player--stop)
  (neoment-media-shutdown)
  (neoment-notify-shutdown)
  (let ((kill-buffer-query-functions nil))
    (dolist (buffer (buffer-list))
      (when (and (buffer-live-p buffer) (neoment--neoment-buffer-p buffer))
        (set-buffer-modified-p nil)
        (kill-buffer buffer))))
  (neoment-ui-cancel-timer)
  (message "Neoment closed"))

;;;; Dispatcher and menu

(defconst neoment-subcommands
  '(("join" . neoment-join)
    ("direct_message" . neoment-direct-message)
    ("knock" . neoment-knock)
    ("logout" . neoment-logout)
    ("rooms" . neoment-pick-room)
    ("open_rooms" . neoment-pick-open-room)
    ("sync_start" . neoment-sync-start)
    ("sync_stop" . neoment-sync-stop)
    ("quit" . neoment-quit)
    ("reload_config" . neoment-reload-config)
    ("clear" . neoment-clear-cache)
    ("toggle_rooms_list" . neoment-toggle-rooms-list)
    ("notification_settings" . neoment-notification-settings)
    ("room_directory" . neoment-room-directory)
    ("left_rooms" . neoment-left-rooms)
    ("preview_room" . neoment-preview-room)
    ("search" . neoment-search)
    ("create_space" . neoment-create-space)
    ("profile" . neoment-profile)
    ("devices" . neoment-devices)
    ("change_password" . neoment-account-change-password)
    ("account_emails" . neoment-account-emails)
    ("deactivate_account" . neoment-account-deactivate)
    ("account_page" . neoment-account-open-page)
    ("create_room" . neoment-create-room)
    ("ignore" . neoment-ignore-user)
    ("unignore" . neoment-unignore-user)
    ("install_encryption_helper" . neoment-crypto-install))
  "Subcommands offered by `neoment-command'.")

;;;###autoload
(defun neoment-command (subcommand)
  "Run the Neoment SUBCOMMAND, chosen with completion."
  (interactive (list (completing-read "Neoment: " neoment-subcommands nil t)))
  (let ((command (cdr (assoc subcommand neoment-subcommands))))
    (when command
      (neoment--init)
      (call-interactively command))))

;;;###autoload (autoload 'neoment-menu "neoment" nil t)
(transient-define-prefix neoment-menu ()
  "Menu of the Neoment commands."
  [["Session"
    ("n" "Log in / toggle room list" neoment)
    ("L" "Log out" neoment-logout)
    ("D" "Sessions" neoment-devices)
    ("A" "Account" neoment-account-menu)
    ("s" "Start sync" neoment-sync-start)
    ("S" "Stop sync" neoment-sync-stop)
    ("Q" "Quit Neoment" neoment-quit)]
   ["Rooms"
    ("j" "Join room, alias or user" neoment-join)
    ("m" "Direct message" neoment-direct-message)
    ("k" "Knock on a room" neoment-knock)
    ("f" "Pick a room" neoment-pick-room)
    ("F" "Pick an open room" neoment-pick-open-room)
    ("/" "Room directory" neoment-room-directory)
    ("x" "Left rooms" neoment-left-rooms)
    ("p" "Preview a room" neoment-preview-room)
    ("g" "Search messages" neoment-search)
    ("C" "Create a space" neoment-create-space)
    ("R" "Create a room" neoment-create-room)
    ("l" "Toggle room list" neoment-toggle-rooms-list)]
   ["Settings"
    ("N" "Notification settings" neoment-notification-settings)
    ("P" "Profile" neoment-profile)
    ("r" "Reload configuration" neoment-reload-config)
    ("c" "Clear cache" neoment-clear-cache)
    ("I" "Ignore a user" neoment-ignore-user)
    ("i" "Unignore a user" neoment-unignore-user)
    ("e" "Install the encryption helper" neoment-crypto-install)]])

;;;###autoload
(defun neoment ()
  "Log in to Matrix, or toggle the room list when logged in."
  (interactive)
  (neoment--init)
  (if (neoment-logged-in-p)
      (neoment-toggle-rooms-list)
    (neoment-login)))

(provide 'neoment)
;;; neoment.el ends here
