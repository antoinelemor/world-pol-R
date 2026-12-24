#' Check WorldPol access and quotas
#'
#' @param key A WorldPol API key. By default the client reads the
#'   `WORLDPOL_API_KEY` environment variable.
#' @param timeout Maximum duration of each request in seconds (0.001 to 120).
#' @return A named list with the tier, usage, quotas and expiry of the current key.
#' @details An HTTP error raises a `worldpol_error` condition with fields
#'   `code`, `status` and `retry_after` (seconds, or `NA` if unavailable).
#'   HTTP 429 additionally has class `worldpol_rate_limit`. Requests are never
#'   automatically retried.
#' @examples
#' \dontrun{
#' wp_me()[c("tier", "used_today", "daily", "page_size")]
#' }
#' @export
wp_me <- function(key = NULL, timeout = 30) {
  data <- wp_get("me", list(), key, timeout)[["data"]]
  if (!is.list(data) || is.null(names(data)) || is.data.frame(data)) invalid_response()
  data
}

#' Read one page of the WorldPol database
#'
#' @description
#' `wp_people()` lists political officeholders and organisations.
#' `wp_institutions()` returns institutions and their codes.
#' `wp_posts()` retrieves public posts with the selected filters.
#'
#' @param country Two-letter ISO country code, for example `"CA"`.
#' @param institution Institution code from `wp_institutions()$data$id`.
#' @param limit Records per page. The server default is 20. See
#'   `wp_me()$page_size` for the maximum.
#' @param cursor Opaque value of `next_cursor` from the preceding page.
#'   Keep the original filters.
#' @param person_id Positive numeric ID from `wp_people()$data$id`.
#' @param platform One of `"x"`, `"bluesky"`, `"facebook"`, `"instagram"`,
#'   `"vk"`, `"telegram"`, `"official"` (articles that official sites publish
#'   about a leader) or `"website"` (personal websites of elected officials).
#' @param since,until Inclusive UTC dates, as Date objects or YYYY-MM-DD strings.
#' @inheritParams wp_me
#' @return A `worldpol_page` with a data frame in `data`, a string or `NULL` in
#'   `next_cursor` and the number of pages read in `pages`. An empty result
#'   returns a zero-row, zero-column data frame.
#' @seealso [wp_collect()], [wp_me()]
#' @examples
#' \dontrun{
#' institutions <- wp_institutions(country = "CA")
#' people <- wp_people(country = "CA", limit = 10)
#' recent <- wp_posts(country = "CA", platform = "bluesky")
#' if (!is.null(recent$next_cursor)) {
#'   more <- wp_posts(country = "CA", platform = "bluesky",
#'                    cursor = recent$next_cursor)
#' }
#' }
#' @export
wp_people <- function(country = NULL, institution = NULL, limit = NULL,
                      cursor = NULL, key = NULL, timeout = 30) {
  wp_page("people", country, institution, limit, cursor, key, timeout)
}

#' @rdname wp_people
#' @export
wp_institutions <- function(country = NULL, institution = NULL, limit = NULL,
                            cursor = NULL, key = NULL, timeout = 30) {
  wp_page("institutions", country, institution, limit, cursor, key, timeout)
}

#' @rdname wp_people
#' @export
wp_posts <- function(country = NULL, institution = NULL, person_id = NULL,
                     platform = NULL, since = NULL, until = NULL, limit = NULL,
                     cursor = NULL, key = NULL, timeout = 30) {
  if (!is.null(person_id)) person_id <- positive_int(person_id, "person_id")
  platforms <- c("x", "bluesky", "facebook", "instagram", "vk", "telegram",
                 "official", "website")
  if (!is.null(platform) && (!scalar_text(platform) || !platform %in% platforms)) {
    stop("platform must be one of: ", paste(platforms, collapse = ", "), ".",
         call. = FALSE)
  }
  since <- iso_day(since)
  until <- iso_day(until)
  if (!is.null(since) && !is.null(until) && since > until) {
    stop("since must be on or before until.", call. = FALSE)
  }
  wp_page("posts", country, institution, limit, cursor, key, timeout,
          person_id = person_id, platform = platform, since = since, until = until)
}

#' Combine a bounded number of pages
#'
#' @param resource One of `"posts"`, `"people"`, `"institutions"`.
#' @param ... Named filters for [wp_posts()], [wp_people()] or [wp_institutions()].
#' @param max_pages Maximum number of requests. Stops earlier at the last page.
#' @inheritParams wp_people
#' @inheritParams wp_me
#' @return A `worldpol_page` object with the combined data frame, the continuation
#'   cursor (if any) and the number of pages read. For incremental saves, read
#'   one page at a time with [wp_posts()], [wp_people()] or [wp_institutions()].
#' @examples
#' \dontrun{
#' result <- wp_collect("posts", country = "CA", max_pages = 2)
#' result$data
#' }
#' @export
wp_collect <- function(resource, ..., max_pages = 5L, cursor = NULL, key = NULL,
                       timeout = 30) {
  positive_int(max_pages, "max_pages")
  if (!scalar_text(resource) || !resource %in% c("posts", "people", "institutions")) {
    stop("resource must be posts, people or institutions.", call. = FALSE)
  }
  read_page <- switch(resource, posts = wp_posts, people = wp_people,
                      institutions = wp_institutions)
  results <- list()
  seen <- cursor
  for (i in seq_len(max_pages)) {
    page <- read_page(..., cursor = cursor, key = key, timeout = timeout)
    results[[i]] <- page$data
    cursor <- page$next_cursor
    if (is.null(cursor)) break
    if (cursor %in% seen) invalid_response()
    seen <- c(seen, cursor)
  }
  new_page(do.call(rbind, results), cursor, length(results))
}

#' @export
print.worldpol_page <- function(x, ...) {
  remaining <- if (is.null(x$next_cursor)) "last page" else "more available"
  cat(sprintf("<WorldPol | %d rows | %d pages | %s>\n", nrow(x$data), x$pages, remaining))
  invisible(x)
}
