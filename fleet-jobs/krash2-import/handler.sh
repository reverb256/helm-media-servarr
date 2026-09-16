#!/bin/bash
# krash2-import handler: process ONE item (path relative to staging root).
exec python3 /data/jobs/krash2-import/import-one.py "/data/media/downloads/krash2-import/$1"
