##############################################################################
# llm_retry.R - a model call that fails for a passing reason is tried again
# (19 Nov 2026, after test run 15: the results call for Malawi timed out after
# 5 minutes, was not tried again, and the document lost its results table).
#
#   * the time limit of one call is raised from ellmer's 5 minutes to 15
#     (LLM_TIMEOUT_S); a results call with ten table images can take longer
#     than 5 minutes;
#   * llm_try(fn) runs fn(); when it fails with a time-out, a dropped
#     connection, a rate limit or a server error, it waits and runs fn() again,
#     up to LLM_TRIES attempts (3). Any other error is returned at once, as
#     before. The result is the answer, or the last error (not raised), so the
#     callers keep their own "FAILED" handling.
#   * fn() must build its own chat (or clone one), so a failed attempt leaves
#     nothing behind in the conversation.
##############################################################################
options(ellmer_timeout_s = as.numeric(Sys.getenv("LLM_TIMEOUT_S", "900")))
LLM_TRIES <- as.integer(Sys.getenv("LLM_TRIES", "3"))
LLM_WAITS <- c(30, 90, 180)

llm_transient <- function(msg) grepl(paste0(
  "time ?out|timed out|Failed to perform HTTP request|curl|connection|reset by peer|broken pipe|",
  "HTTP (408|409|429|5[0-9][0-9])|rate limit|overloaded|server error|Service Unavailable|Bad Gateway|Gateway Timeout|",
  "Internal Server Error|temporarily"), msg, ignore.case = TRUE)

llm_try <- function(fn, label = "model call", tries = LLM_TRIES) {
  for (k in seq_len(tries)) {
    r <- tryCatch(fn(), error = function(e) e)
    if (!inherits(r, "error")) {
      if (k > 1) cat(sprintf("  %s: answered at attempt %d\n", label, k))
      return(r)
    }
    msg <- gsub("\\s+", " ", conditionMessage(r))
    if (!llm_transient(msg) || k == tries) return(r)
    w <- LLM_WAITS[min(k, length(LLM_WAITS))]
    cat(sprintf("  %s: attempt %d of %d failed (%s); trying again in %d s\n", label, k, tries, substr(msg, 1, 70), w))
    Sys.sleep(w)
  }
}
