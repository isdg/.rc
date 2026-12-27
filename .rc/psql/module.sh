#!/usr/bin/env bash
# Module: psql startup file and libpq connection services. ~/.pgpass is
# never linked: git would check it out 0644, and libpq ignores it unless 0600.

link psql/psqlrc "$HOME/.psqlrc"
link psql/pg_service.conf "$HOME/.pg_service.conf"
