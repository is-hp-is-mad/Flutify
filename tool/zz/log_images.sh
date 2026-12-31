# TEMPORARY: prints the pictures of a folder into the job log.
for f in "$1"/*.jpg; do [ -f "$f" ] && echo "IMG $(basename "$f") $(base64 < "$f" | tr -d '\n')"; done; exit 0
