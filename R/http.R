# A condition records only a known code, the status and the retry delay.
# In particular, no response body or curl handle is part of an error.
wp_abort <- function(code, message, status = NA_integer_, retry = NA_real_) {
  classes <- if (identical(code, "rate_limited")) "worldpol_rate_limit"
  stop(structure(
    list(message = message, call = NULL, code = code,
         status = status, retry_after = retry),
    class = c(classes, "worldpol_error", "error", "condition")
  ))
}

wp_http_error <- function(status, headers) {
  retry <- curl::parse_headers_list(headers)[["retry-after"]]
  delay <- if (is.character(retry) && length(retry) == 1L &&
               grepl("^[0-9]{1,10}$", retry)) as.numeric(retry) else NA_real_
  if (status >= 300L && status < 400L) {
    wp_abort("redirect", "WorldPol returned a redirect. Request stopped.", status)
  }
  issue <- switch(as.character(status),
    "400" = c("invalid", "Check the filters, dates, cursor and page size."),
    "401" = c("unauthorized", "Check your WorldPol API key and its expiration date."),
    "403" = c("forbidden", "This key does not allow the requested operation."),
    "429" = c("rate_limited", "WorldPol quota reached. Check retry_after before retrying."),
    "503" = c("unavailable", "The WorldPol API is temporarily unavailable."),
    c("http_error", paste("WorldPol returned HTTP", status))
  )
  wp_abort(issue[1], issue[2], status, delay)
}

invalid_response <- function() {
  wp_abort("invalid_response", "Unexpected WorldPol response.", 200L)
}

scalar_text <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) && nzchar(trimws(x))
}

positive_int <- function(x, label) {
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) ||
      x <= 0 || x != floor(x)) {
    stop(paste(label, "must be a positive integer."), call. = FALSE)
  }
  format(x, scientific = FALSE, trim = TRUE)
}

iso_day <- function(value) {
  if (is.null(value)) return(NULL)
  if (inherits(value, "Date")) value <- format(value, "%Y-%m-%d")
  if (!scalar_text(value) || !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", value) ||
      !identical(format(as.Date(value, format = "%Y-%m-%d")), value)) {
    stop("Use a calendar date in YYYY-MM-DD format.", call. = FALSE)
  }
  value
}

# Keep the transport separate so tests can exercise real parsing without a key.
fetch_worldpol <- function(url, key, timeout) {
  handle <- curl::new_handle(
    timeout_ms = as.integer(timeout * 1000),
    followlocation = FALSE, ssl_verifypeer = TRUE, ssl_verifyhost = 2L,
    useragent = "world-pol-R/1.0.0"
  )
  curl::handle_setheaders(handle, Authorization = paste("Bearer", key),
                          Accept = "application/json")
  curl::curl_fetch_memory(url, handle = handle)
}

wp_get <- function(resource, params, key, timeout) {
  if (is.null(key)) key <- Sys.getenv("WORLDPOL_API_KEY")
  if (!scalar_text(key) || !grepl("^[a-zA-Z0-9._~-]+$", key, perl = FALSE)) {
    stop("Set WORLDPOL_API_KEY to the key supplied by WorldPol.", call. = FALSE)
  }
  if (!is.numeric(timeout) || length(timeout) != 1L || !is.finite(timeout) ||
      timeout < 0.001 || timeout > 120) {
    stop("timeout must be between 0.001 and 120 seconds.", call. = FALSE)
  }
  url <- paste0("https://world-pol.com/api/v1/", resource)
  params <- Filter(Negate(is.null), params)
  if (length(params)) {
    values <- vapply(params, function(x) curl::curl_escape(enc2utf8(x)), character(1))
    query <- paste0(names(params), "=", values, collapse = "&")
    url <- paste0(url, "?", query)
  }
  reply <- tryCatch(
    fetch_worldpol(url, key, timeout),
    error = function(e) wp_abort("transport", "Unable to reach the WorldPol API.")
  )
  if (reply$status_code != 200L) wp_http_error(reply$status_code, reply$headers)
  if (length(reply$content) > 96 * 1024^2) invalid_response()
  # Parsing a raw response as a URL or file would perform a second read.
  body <- tryCatch(rawToChar(reply$content), error = function(e) invalid_response())
  if (!startsWith(trimws(body), "{")) invalid_response()
  result <- tryCatch(
    jsonlite::fromJSON(body, simplifyMatrix = FALSE, bigint_as_char = TRUE),
    error = function(e) invalid_response()
  )
  if (!"data" %in% names(result)) invalid_response()
  result
}

new_page <- function(data, cursor, pages = 1L) {
  structure(list(data = data, next_cursor = cursor, pages = pages), class = "worldpol_page")
}

wp_page <- function(resource, country, institution, limit, cursor, key, timeout, ...) {
  if (!is.null(country)) {
    if (!scalar_text(country) || !grepl("^[A-Za-z]{2}$", country)) {
      stop("country must be a two-letter ISO code.", call. = FALSE)
    }
    country <- toupper(country)
  }
  if (!is.null(institution) && !scalar_text(institution)) {
    stop("institution must be a non-empty string.", call. = FALSE)
  }
  if (!is.null(cursor) && !scalar_text(cursor)) {
    stop("cursor must be a non-empty string.", call. = FALSE)
  }
  if (!is.null(limit)) limit <- positive_int(limit, "limit")
  params <- list(country = country, institution = institution, limit = limit,
                 cursor = cursor, ...)
  result <- wp_get(resource, params, key, timeout)
  rows <- result[["data"]]
  if (identical(rows, list())) rows <- data.frame()
  next_cursor <- result[["next_cursor"]]
  if (!is.data.frame(rows) || !"next_cursor" %in% names(result) ||
      (!is.null(next_cursor) && !scalar_text(next_cursor))) invalid_response()
  new_page(rows, next_cursor)
}
