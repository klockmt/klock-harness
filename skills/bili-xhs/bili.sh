#!/usr/bin/env bash
# Reads Bilibili without an account, through the API its own site uses. That API is not
# documented and can change. Needs curl and jq.
set -euo pipefail

API=https://api.bilibili.com

usage() {
    cat <<'USAGE'
Usage: bili.sh search WORDS...   up to 20 videos
       bili.sh video LINK        title, author, description and numbers
       bili.sh comments LINK     the few top comments shown without an account

LINK is a bilibili.com or b23.tv link, a BV id or an av id. Prints JSON.
USAGE
}

die() {
    printf 'bili.sh: %s\n' "$*" >&2
    exit 1
}

# No browser user agent on purpose: the site refuses a made-up one and accepts curl's.
get() { curl -sS --proto =https --max-time 20 "$@" || die "could not reach the site"; }

# api PATH [CURL OPTION...]: the `data` of the site's answer, or stop with its reason.
# Without the referer the site turns away about half of the searches (HTTP 412).
api() {
    local path=$1 answer
    shift
    answer=$(get -G -e https://www.bilibili.com/ "$API$path" "$@")
    jq -e 'has("code")' >/dev/null 2>&1 <<<"$answer" ||
        die "the answer is not the expected JSON; the site may be refusing this network. Wait, do not retry in a loop"
    [[ $(jq .code <<<"$answer") == 0 ]] ||
        die "the site refused with code $(jq -r '"\(.code): \(.message)"' <<<"$answer")"
    jq .data <<<"$answer"
}

# video_id LINK: the API parameter that names the video, bvid=... or aid=...
video_id() {
    local link=$1
    if [[ $link =~ ^(https?://)?b23\.tv/([A-Za-z0-9]+) ]]; then
        link=$(get -o /dev/null -w '%{redirect_url}' "https://b23.tv/${BASH_REMATCH[2]}")
    fi
    if [[ $link =~ (^|/)(BV[A-Za-z0-9]{10})([/?#]|$) ]]; then
        echo "bvid=${BASH_REMATCH[2]}"
    elif [[ $link =~ (^|/)av([0-9]+)([/?#]|$) ]]; then
        echo "aid=${BASH_REMATCH[2]}"
    else
        die "'$1' is not a video: expected a bilibili.com/video or b23.tv link, a BV id or an av id"
    fi
}

# search WORDS: refused without the visitor cookie, which the site gives to anyone.
search() {
    local visitor
    visitor=$(api /x/frontend/finger/spi | jq -r .b_3)
    api /x/web-interface/search/type -H "Cookie: buvid3=$visitor" \
        --data-urlencode search_type=video --data-urlencode "keyword=$1" | jq '
        def plain: gsub("<[^>]*>"; "") | gsub("&lt;"; "<") | gsub("&gt;"; ">")
            | gsub("&quot;"; "\"") | gsub("&#39;"; "\u0027") | gsub("&amp;"; "&");
        [.result[]? | select(.type == "video") | {
            title: (.title | plain), url: "https://www.bilibili.com/video/\(.bvid)",
            author, date: (.pubdate | todate[0:10]), duration, views: .play, likes: .like,
            comments: .review, description}]'
}

video() {
    local id
    id=$(video_id "$1")
    api /x/web-interface/view --data-urlencode "$id" | jq '{
        title, url: "https://www.bilibili.com/video/\(.bvid)", author: .owner.name,
        date: (.pubdate | todate[0:10]), seconds: .duration, parts: .videos,
        views: .stat.view, likes: .stat.like, comments: .stat.reply, description: .desc}'
}

# comments LINK: `total` counts them all; `top` has the ones the site shows.
comments() {
    local id aid
    id=$(video_id "$1")
    aid=$(api /x/web-interface/view --data-urlencode "$id" | jq .aid)
    api /x/v2/reply --data-urlencode type=1 --data-urlencode sort=1 --data-urlencode "oid=$aid" | jq '
        def comment: {author: .member.uname, date: (.ctime | todate[0:10]), likes: .like,
            text: .content.message};
        {total: .page.count, top: [.replies[]? | comment + {replies: [.replies[]? | comment]}]}'
}

main() {
    if [[ $# -lt 2 ]]; then
        usage >&2
        exit 2
    fi
    local command=$1
    shift
    case $command in
    search | video | comments) "$command" "$*" ;;
    *) die "unknown command '$command': expected search, video or comments" ;;
    esac
}

main "$@"
