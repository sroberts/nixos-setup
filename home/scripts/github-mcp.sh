# shellcheck shell=bash
token=$(gh auth token 2>/dev/null || true)
if [ -n "$token" ]; then
  export GITHUB_PERSONAL_ACCESS_TOKEN="$token"
fi
exec github-mcp-server stdio
