# `gh api graphql` for queries only: the same flags, but it refuses a
# document that mentions a mutation. Claude Code runs it without asking
# (development.nix), where `gh api graphql` asks because `-f` is how it
# takes the query. Flags it doesn't know are refused rather than passed on,
# so the document can only come from the command line, where it's checked.

usage() {
  echo "usage: gh-graphql-read -f query=DOCUMENT [-f|-F NAME=VALUE]... [--jq EXPR] [--paginate] [--slurp]" >&2
  exit 2
}

args=()
query=
have_query=
while [ $# -gt 0 ]; do
  case $1 in
    -f | --raw-field | -F | --field)
      [ $# -ge 2 ] || usage
      flag=$1 field=$2
      shift 2
      [[ $field == *=* ]] || usage
      if [ "${field%%=*}" = query ]; then
        # -F reads the value from a file when it starts with @
        [[ $flag == -f || $flag == --raw-field ]] || usage
        [ -z "$have_query" ] || usage
        have_query=1 query=${field#*=}
      else
        [[ ($flag == -F || $flag == --field) && ${field#*=} == @* ]] && usage
        args+=("$flag" "$field")
      fi
      ;;
    -q | --jq)
      [ $# -ge 2 ] || usage
      args+=("$1" "$2")
      shift 2
      ;;
    --paginate | --slurp)
      args+=("$1")
      shift
      ;;
    *) usage ;;
  esac
done
[ -n "$have_query" ] || usage

# Any mention, in a comment or a name included: a false refusal only means
# using `gh api graphql` and approving it
if [[ ${query,,} == *mutation* ]]; then
  echo "gh-graphql-read: the document mentions a mutation; use gh api graphql" >&2
  exit 1
fi

exec gh api graphql -f query="$query" "${args[@]}"
