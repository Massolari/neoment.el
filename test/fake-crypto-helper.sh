#!/bin/sh
# Stand-in for the encryption helper in neoment-crypto-test.el.
# Every request is appended to the file $FAKE_LOG.  $FAKE_MODE changes
# the behavior.

passphrase=1111111111111111111111111111111111111111111111111111111111111111
[ "$FAKE_MODE" = crash ] && exit 1

while IFS= read -r line; do
    printf '%s\n' "$line" >> "$FAKE_LOG"
    id=${line#*\"id\":}
    id=${id%%,*}
    case $line in
        *'"command":"hello"'*)
            version=6
            [ "$FAKE_MODE" = version ] && version=5
            printf '{"id":%s,"result":{"protocol":%s,"version":"x"}}\n' "$id" "$version" ;;
        *'"command":"generate_passphrase"'*)
            printf '{"id":%s,"result":{"passphrase":"%s"}}\n' "$id" "$passphrase" ;;
        *'"command":"init"'*)
            store=${line#*\"store_path\":\"}
            store=${store%%\"*}
            given=${line#*\"passphrase\":\"}
            given=${given%%\"*}
            file=$store/matrix-sdk-crypto.sqlite3
            replace=
            case $line in *'"replace":true'*) replace=1 ;; esac
            if [ "$FAKE_MODE" = locked ] || [ "$FAKE_MODE$replace" = locked-replace1 ]; then
                printf '{"id":%s,"error":{"code":"store_locked","message":"locked"}}\n' "$id"
            elif [ -z "$replace" ] && [ -e "$file" ] && [ "$(cat "$file")" != "$given" ]; then
                printf '{"id":%s,"error":{"code":"store_passphrase","message":"wrong"}}\n' "$id"
            else
                printf '%s' "$given" > "$file"
                printf '{"id":%s,"result":{}}\n' "$id"
            fi ;;
        *'"command":"receive_sync_changes"'*)
            # What happens to a response whose next_batch is "bad".
            case $FAKE_MODE$line in
                sync-hang*'"next_batch":"bad"'*) ;;
                sync-die*'"next_batch":"bad"'*) exit 1 ;;
                sync-error*'"next_batch":"bad"'*)
                    printf '{"id":%s,"error":{"code":"store_error","message":"full"}}\n' "$id" ;;
                sync-refuse*'"next_batch":"bad"'*)
                    printf '{"id":%s,"error":{"code":"bad_request","message":"bad"}}\n' "$id" ;;
                *'"next_batch":"keys"'*)
                    printf '{"id":%s,"result":{"room_keys":[{"room_id":"!r:s","session_id":"S"}]}}\n' "$id" ;;
                *) printf '{"id":%s,"result":{"room_keys":[]}}\n' "$id" ;;
            esac ;;
        *'"command":"outgoing_requests"'*)
            case $FAKE_MODE in
                outgoing-error)
                    printf '{"id":%s,"error":{"code":"store_error","message":"full"}}\n' "$id" ;;
                outgoing-die) exit 1 ;;
                *) printf '{"id":%s,"result":{"requests":[]}}\n' "$id" ;;
            esac ;;
        *'"command":"update_tracked_users"'*|*'"command":"mark_request_as_sent"'*)
            printf '{"id":%s,"result":{}}\n' "$id" ;;
        *'"command":"decrypt"'*)
            # The ciphertext says what happens to the event.
            case $line in
                *'"ciphertext":"die'*) exit 1 ;;
                *'"ciphertext":"hang'*) ;;
                *'"ciphertext":"error:'*)
                    code=${line#*\"ciphertext\":\"error:}
                    printf '{"id":%s,"error":{"code":"%s","message":"no"}}\n' "$id" "${code%%\"*}" ;;
                *'"ciphertext":"garbage'*)
                    printf '{"id":%s,"result":{"event":"{not json"}}\n' "$id" ;;
                *)
                    printf '{"id":%s,"result":{"event":"{\\"type\\":\\"m.room.message\\",\\"content\\":{\\"msgtype\\":\\"m.text\\",\\"body\\":\\"hi\\"}}"}}\n' "$id" ;;
            esac ;;
        *'"command":"encrypt"'*)
            # The text of the message says what happens to it.
            case $line in
                *'\"body\":\"die'*) exit 1 ;;
                *'\"body\":\"hang'*) ;;
                *'\"body\":\"error:'*)
                    code=${line#*\"body\\\":\\\"error:}
                    printf '{"id":%s,"error":{"code":"%s","message":"no"}}\n' "$id" "${code%%\\*}" ;;
                *)
                    printf '{"id":%s,"result":{"content":"{\\"ciphertext\\":\\"C\\"}"}}\n' "$id" ;;
            esac ;;
        *'"command":"decrypt_attachment"'*)
            source=${line#*\"source\":\"}
            source=${source%%\"*}
            target=${line#*\"target\":\"}
            target=${target%%\"*}
            # The ciphertext says what happens to the file.
            content=$(cat "$source")
            case $content in
                die*) printf partial > "$target"; exit 1 ;;
                hang*) printf partial > "$target" ;;
                error:*)
                    printf '{"id":%s,"error":{"code":"%s","message":"no"}}\n' "$id" "${content#error:}" ;;
                *)
                    tr a-z A-Z < "$source" > "$target"
                    printf '{"id":%s,"result":{}}\n' "$id" ;;
            esac ;;
        *'"command":"encrypt_attachment"'*)
            source=${line#*\"source\":\"}
            source=${source%%\"*}
            target=${line#*\"target\":\"}
            target=${target%%\"*}
            # The file says what happens to it.
            content=$(cat "$source")
            file='{"v":"v2","key":{"kty":"oct","alg":"A256CTR","ext":true,"key_ops":["encrypt","decrypt"],"k":"Voq2nkPme_x8no5-Tjq_laDAdxE6iDbxnlQXxwFPgE4"},"iv":"i0DovxYdJEcAAAAAAAAAAA","hashes":{"sha256":"ANdt819a8bZl4jKy3Z+jcqtiNICa2y0AW4BBJ/iQRAU"}}'
            case $content in
                die*) printf partial > "$target"; exit 1 ;;
                hang*) printf partial > "$target" ;;
                error:*)
                    code=${content#error:}
                    printf '{"id":%s,"error":{"code":"%s","message":"no"}}\n' "$id" "${code%% *}" ;;
                *)
                    tr A-Za-z N-ZA-Mn-za-m < "$source" > "$target"
                    case $content in
                        "no file"*) file=null ;;
                        "bad file"*) file='{"v":"v1"}' ;;
                    esac
                    printf '{"id":%s,"result":{"file":%s}}\n' "$id" "$file" ;;
            esac ;;
        *'"command":"die"'*) exit 1 ;;
        *'"command":"echo"'*) printf '{"id":%s,"result":%s}\n' "$id" "$line" ;;
        *'"command":"fail"'*)
            printf '{"id":%s,"error":{"code":"bad","message":"Went wrong"}}\n' "$id" ;;
    esac
done
[ "$FAKE_MODE" = stubborn ] && exec sleep 60
exit 0
