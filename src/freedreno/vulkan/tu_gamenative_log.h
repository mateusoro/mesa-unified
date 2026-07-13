/*
 * SPDX-License-Identifier: MIT
 *
 * Lightweight lifecycle logging for the GameNative-managed Turnip package.
 * This is deliberately opt-in: it writes only when GameNative provides both
 * GAMENATIVE_TURNIP_MOD=1 and a per-session GAMENATIVE_TURNIP_LOG_FILE.
 */

#ifndef TU_GAMENATIVE_LOG_H
#define TU_GAMENATIVE_LOG_H

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#include "util/os_misc.h"

static inline bool
tu_gamenative_log_enabled(void)
{
   const char *enabled = os_get_option("GAMENATIVE_TURNIP_MOD");
   const char *path = os_get_option("GAMENATIVE_TURNIP_LOG_FILE");

   return path && path[0] && enabled &&
      (!strcmp(enabled, "1") || !strcmp(enabled, "true") ||
       !strcmp(enabled, "TRUE") || !strcmp(enabled, "yes") ||
       !strcmp(enabled, "on"));
}

static inline void
tu_gamenative_log(const char *format, ...)
{
   if (!tu_gamenative_log_enabled())
      return;

   const char *path = os_get_option("GAMENATIVE_TURNIP_LOG_FILE");
   FILE *file = fopen(path, "a");
   if (!file)
      return;

   va_list args;
   va_start(args, format);
   vfprintf(file, format, args);
   va_end(args);
   fputc('\n', file);
   fclose(file);
}

#endif /* TU_GAMENATIVE_LOG_H */
