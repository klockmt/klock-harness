#!/usr/bin/env bash
# Tests of the bili-xhs skill's script with a fake curl; no network. Run: bash tests/test-bili.sh
# shellcheck disable=SC2016,SC2034,SC2154 # check runs its conditions, tmp and calls come from helpers.sh
set -uo pipefail
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

# FakeBilibili: answers like the site, by the address asked for. $search replaces the search's answer.
fake curl 'case "$*" in
    *finger/spi*) echo "{\"code\": 0, \"data\": {\"b_3\": \"visitor\"}}" ;;
    *search/type*) printf "%s\n" "$SEARCH" ;;
    *BV0000000000*) echo "{\"code\": -404, \"message\": \"gone\"}" ;;
    *web-interface/view*) echo "{\"code\": 0, \"data\": {\"bvid\": \"BV1xx411c7mD\", \"aid\": 2, \"title\": \"first\", \"owner\": {\"name\": \"ann\"}, \"pubdate\": 0, \"duration\": 61, \"videos\": 1, \"stat\": {\"view\": 9, \"like\": 8, \"reply\": 7}, \"desc\": \"d\"}}" ;;
    *v2/reply*) echo "{\"code\": 0, \"data\": {\"page\": {\"count\": 7}, \"replies\": $REPLIES}}" ;;
    *b23.tv/good*) printf "https://www.bilibili.com/video/BV1xx411c7mD?p=1" ;;
    *b23.tv/*) ;;
    *) exit 6 ;;
    esac'
comment='{"member": {"uname": "bob"}, "ctime": 0, "like": 5, "content": {"message": "hi"}, "replies": null}'
found='{"code": 0, "data": {"result": [
    {"type": "video", "bvid": "BV1xx411c7mD", "title": "<em class=\"keyword\">A</em> &amp; &quot;B&quot;", "author": "ann", "pubdate": 0, "duration": "1:01", "play": 9, "like": 8, "review": 7, "description": "d"},
    {"type": "ketang", "title": "an ad"}]}}'

# bili ARGS...: run the script against the fake; sets $out, $err and $rc
bili() {
    rm -f "$calls"
    out=$(env -i PATH="$fakes:$basics" SEARCH="${search:-$found}" REPLIES="${replies:-[$comment]}" \
        "$repo/skills/bili-xhs/bili.sh" "$@" 2>"$tmp/err")
    rc=$?
    err=$(cat "$tmp/err")
}
asked() { grep -qF -- "$1" "$calls"; }

bili search 'a&b' c
check "search: a video, without the site's markup" '[[ $rc == 0 && $(jq -r ".[0].title" <<<"$out") == "A & \"B\"" ]]'
check "search: link and date are ready to use" '[[ $(jq -r ".[0] | .url, .date" <<<"$out" | xargs) == "https://www.bilibili.com/video/BV1xx411c7mD 1970-01-01" ]]'
check "search: what is not a video stays out" '[[ $(jq length <<<"$out") == 1 ]]'
check "search: the words go encoded, with the visitor cookie" 'asked "--data-urlencode keyword=a&b c" && asked "Cookie: buvid3=visitor"'
check "every call names the site as referer" '! grep -v -- "-e https://www.bilibili.com/" "$calls"'

search='<html>banned</html>' bili search x
check "a page instead of JSON: says to wait" '[[ $rc == 1 && -z $out && $err == *"do not retry in a loop"* ]]'
search='{"code": 0, "data": {"numResults": 0}}' bili search x
check "search: nothing found is an empty list" '[[ $rc == 0 && $(jq -c . <<<"$out") == "[]" ]]'

for link in BV1xx411c7mD 'https://www.bilibili.com/video/BV1xx411c7mD/?p=2' https://b23.tv/good b23.tv/good; do
    bili video "$link"
    check "video: $link" '[[ $rc == 0 && $(jq -r .author <<<"$out") == ann ]] && asked "bvid=BV1xx411c7mD"'
done
bili video https://www.bilibili.com/video/av2
check "video: an av link" '[[ $rc == 0 ]] && asked "aid=2"'
bili video BV0000000000
check "video: the site's refusal is shown" '[[ $rc == 1 && $err == *"-404: gone"* ]]'
for link in https://example.com/x BV123 https://b23.tv/dead 'file:///etc/passwd'; do
    bili video "$link"
    check "not a video: $link" '[[ $rc == 1 && $err == *"$link"* ]] && ! grep -q "web-interface/view" "$calls" 2>/dev/null'
done

bili comments BV1xx411c7mD
check "comments: the total and the ones shown" '[[ $rc == 0 && $(jq -c "[.total, .top[0].author, .top[0].text, .top[0].replies]" <<<"$out") == "[7,\"bob\",\"hi\",[]]" ]] && asked "oid=2"'
replies=null bili comments BV1xx411c7mD
check "comments: none is an empty list" '[[ $rc == 0 && $(jq -c .top <<<"$out") == "[]" ]]'

bili search
check "no words: shows the usage" '[[ $rc == 2 && $err == Usage* && ! -e $calls ]]'
bili like BV1xx411c7mD
check "an unknown command is refused by name" '[[ $rc == 1 && $err == *"like"* && ! -e $calls ]]'
finish
