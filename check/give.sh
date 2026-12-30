#!/bin/bash
# give.sh <folder> <branch>
rm -rf /tmp/give; cp -R "$1" /tmp/give; cd /tmp/give; git init -q -b "$2"; git add -A; git -c user.name=film -c user.email=film@localhost commit -qm "Throwaway"; git push -qf "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "$2"
