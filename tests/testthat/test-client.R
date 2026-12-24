reply <- function(body, status = 200L, retry = NULL) {
  header <- c(sprintf("HTTP/1.1 %d Example", status),
              if (!is.null(retry)) paste("Retry-After:", retry), "", "")
  list(status_code = status, content = charToRaw(body),
       headers = charToRaw(paste(header, collapse = "\r\n")))
}

test_that("the current key is loaded from the environment and absent from URLs", {
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) {
    expect_identical(url, "https://world-pol.com/api/v1/me")
    expect_identical(key, "local-only")
    expect_equal(timeout, 7)
    reply('{"data":{"daily":1000,"tier":"research"}}')
  })
  Sys.setenv(WORLDPOL_API_KEY = "local-only")
  expect_equal(wp_me(timeout = 7)$tier, "research")
  Sys.unsetenv("WORLDPOL_API_KEY")
  expect_error(wp_me(), "WORLDPOL_API_KEY")
})

test_that("post filters and cursors are escaped individually", {
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) {
    expect_identical(url, paste0(
      "https://world-pol.com/api/v1/posts?country=CA&institution=CA&limit=20",
      "&cursor=a%2B%2F%3D%26country%3DUS&person_id=12&platform=instagram",
      "&since=2026-10-01&until=2026-10-31"
    ))
    reply('{"data":[{"text":"Test","views":null,"likes":0}],"next_cursor":"resume"}')
  })
  page <- wp_posts(country = "ca", institution = "CA", limit = 20, person_id = 12,
                   cursor = "a+/=&country=US", platform = "instagram",
                   since = as.Date("2026-10-01"), until = "2026-10-31", key = "local-only")
  expect_s3_class(page, "worldpol_page")
  expect_s3_class(page$data, "data.frame")
  expect_true(is.na(page$data$views))
  expect_equal(page$data$likes, 0L)
  expect_identical(page$next_cursor, "resume")
  expect_output(print(page), "more available")
})

test_that("each source can be selected and no other", {
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) {
    reply(paste0('{"data":[{"url":"', url, '"}],"next_cursor":null}'))
  })
  for (source in c("x", "vk", "telegram", "official", "website")) {
    page <- wp_posts(platform = source, key = "local-only")
    expect_true(endsWith(page$data$url, paste0("posts?platform=", source)))
  }
  expect_error(wp_posts(platform = "other", key = "local-only"), "platform must be")
})

test_that("nested platform arrays and institution identifiers are kept", {
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) {
    if (endsWith(url, "institutions?country=CA")) {
      return(reply('{"data":[{"id":"CA","name_fr":"Chambre"}],"next_cursor":null}'))
    }
    expect_true(endsWith(url, "people?institution=CA"))
    reply(paste0('{"data":[{"id":42,"platforms":["bluesky","x"]},',
                 '{"id":47,"platforms":[]}],"next_cursor":null}'))
  })
  code <- wp_institutions(country = "CA", key = "local-only")$data$id[1]
  page <- wp_people(institution = code, key = "local-only")
  expect_equal(page$data$id, c(42, 47))
  expect_identical(page$data$platforms[[1]], c("bluesky", "x"))
  expect_identical(page$data$platforms[[2]], character())
  expect_null(page$next_cursor)
})

test_that("a page cap preserves the continuation and original filters", {
  count <- 0L
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) {
    count <<- count + 1L
    expect_true(grepl("country=US", url, fixed = TRUE))
    if (count == 1L) return(reply('{"data":[{"id":1}],"next_cursor":"a"}'))
    if (count == 2L) {
      expect_true(grepl("cursor=a", url, fixed = TRUE))
      return(reply('{"data":[{"id":2}],"next_cursor":"b"}'))
    }
    expect_true(grepl("cursor=b", url, fixed = TRUE))
    reply('{"data":[],"next_cursor":null}')
  })
  first <- wp_collect("people", country = "US", max_pages = 2, key = "local-only")
  expect_identical(count, 2L)
  expect_identical(first$next_cursor, "b")
  expect_equal(first$data$id, c(1, 2))
  last <- wp_collect("people", cursor = first$next_cursor, country = "US", key = "local-only")
  expect_identical(count, 3L)
  expect_identical(last$pages, 1L)
  expect_null(last$next_cursor)
  expect_identical(last$data, data.frame())
})

test_that("a repeated cursor stops collection", {
  local_mocked_bindings(fetch_worldpol = function(...) {
    reply('{"data":[],"next_cursor":"repeat"}')
  })
  expect_error(wp_collect("posts", key = "local-only", cursor = "repeat"),
               class = "worldpol_error")
})

test_that("input errors are rejected before transport", {
  count <- 0L
  local_mocked_bindings(fetch_worldpol = function(...) {
    count <<- count + 1L
    reply('{"data":[],"next_cursor":null}')
  })
  for (invalid in list("", "first\nsecond", "first\r", "a b", NA)) {
    expect_error(wp_me(key = invalid), "WORLDPOL_API_KEY")
  }
  for (bad in list(list(country = "CAN"), list(limit = 0), list(limit = TRUE),
                   list(cursor = ""), list(institution = " "), list(timeout = 0),
                   list(person_id = 1.2), list(platform = "other"),
                   list(since = "2026-02-29"), list(until = "2026-01-15T03:01:00Z"),
                   list(since = "2026-03-01", until = "2026-02-27"))) {
    expect_error(do.call(wp_posts, c(bad, list(key = "local-only"))))
  }
  expect_error(wp_collect("https://example.org/", key = "local-only"))
  expect_error(wp_collect("posts", max_pages = -1, key = "local-only"))
  expect_identical(count, 0L)
})

test_that("redirects, authentication failures and quota errors are sanitised", {
  count <- 0L
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) {
    count <<- count + 1L
    reply("local-only", status, "65")
  })
  for (status in c(302L, 307L, 400L, 401L, 403L, 503L, 429L)) {
    err <- tryCatch(wp_me(key = "local-only"), worldpol_error = identity)
    expect_s3_class(err, "worldpol_error")
    expect_identical(err$status, status)
    expect_false(grepl("local-only", conditionMessage(err), fixed = TRUE))
  }
  expect_identical(count, 7L)
  expect_s3_class(err, "worldpol_rate_limit")
  expect_equal(err$retry_after, 65)
})

test_that("malformed replies do not become empty results", {
  local_mocked_bindings(fetch_worldpol = function(...) reply(body))
  for (body in c("local-only", "https://example.org/", '{"data":[]}',
                 '{"data":false,"next_cursor":null}', '{"data":[],"next_cursor":1}')) {
    err <- tryCatch(wp_posts(key = "local-only"), worldpol_error = identity)
    expect_identical(err$code, "invalid_response")
    expect_false(grepl("local-only", conditionMessage(err), fixed = TRUE))
  }
})

test_that("connection errors do not expose headers", {
  local_mocked_bindings(fetch_worldpol = function(url, key, timeout) stop(key))
  err <- tryCatch(wp_me(key = "local-only"), worldpol_error = identity)
  expect_identical(err$code, "transport")
  expect_false(grepl("local-only", conditionMessage(err), fixed = TRUE))
})
