# WorldPol for R

[Français](README.fr.md) · [API reference](https://world-pol.com/api/v1?lang=en) · [Access](https://world-pol.com/acces?lang=en)

WorldPol links posts on X, Bluesky, Facebook and Instagram to public officials and international organisations. The R client returns data frames that can be joined by person or institution.

## Installation

With access to the repository, run the following commands in a terminal. The package requires R 4.1 or later, curl and jsonlite.

```sh
git clone git@github.com:antoinelemor/world-pol-R.git
Rscript -e 'install.packages(c("curl", "jsonlite"), repos = "https://cloud.r-project.org")'
R CMD INSTALL world-pol-R
```

Use a secrets manager to set the `WORLDPOL_API_KEY` environment variable before starting R. This key is separate from the passkey used on the website. Keep it out of your scripts, notebooks, history and shared output.

```r
library(worldpol)
access <- wp_me()
access[c("tier", "daily", "used_today", "page_size")]
```

## What do members of the Canadian House of Commons post?

`country = "CA"` selects Canada, while `institution = "CA"` selects the Canadian House of Commons. The directory’s `id` is the `person_id` on a post.

```r
institutions <- wp_institutions(country = "CA")$data
if (nrow(institutions)) institutions[c("id", "name_en")]

people <- wp_people(institution = "CA", limit = 10)$data
if (nrow(people)) {
  posts <- wp_posts(person_id = people$id[1])$data
  if (nrow(posts)) print(posts[c("posted_at", "platform", "url")])
}
```

Count posts by platform over the previous seven complete UTC days. The example reads at most five pages and reports whether more remain.

```r
today <- as.Date(Sys.time(), tz = "UTC")
week <- wp_collect("posts", institution = "CA", since = today - 7,
                   until = today - 1, limit = access$page_size, max_pages = 5)
table(week$data$platform)
if (!is.null(week$next_cursor)) message("Partial count. More pages are available.")
```

## Query options

| Function | Result |
| --- | --- |
| `wp_me()` | Current tier, quotas, usage and expiry |
| `wp_institutions()` | Codes, bilingual names and directory counts |
| `wp_people()` | People and organisations, offices and platforms |
| `wp_posts()` | Posts, source links, timestamps and available metrics |

All three lists accept `country`, `institution`, `limit` and `cursor`. Filters apply together. `wp_posts()` also accepts `person_id`, `platform` (`x`, `bluesky`, `facebook`, `instagram`), `since` and `until` (inclusive UTC dates as `Date` or `YYYY-MM-DD`). The default page size is 20.

Single-page queries and `wp_collect()` return a data frame in `$data`, the number of pages in `$pages` and a continuation in `$next_cursor`. To resume, pass this value as `cursor` with the original filters and the same account. A value of `NULL` marks the last page.

A missing metric is `NA`. A measured zero is `0`. Inspect `truncated` before analysing text. Coverage varies by country and platform. See the [method](https://world-pol.com/methode?lang=en) and [access terms](https://world-pol.com/conditions?lang=en).

## Quotas and errors

Every page uses one request. The client does not follow redirects or retry automatically. Each request has a 30-second timeout by default. Change it with `timeout = 60`. For long queries, save the data and the next cursor after each page.

```r
tryCatch(
  wp_posts(country = "CA", platform = "bluesky"),
  worldpol_rate_limit = function(e) message("Retry delay in seconds ", e$retry_after),
  worldpol_error = function(e) message(e$status, " ", e$code)
)
```

HTTP 400 indicates invalid filters, page size or cursor. For 401, check the key and its expiry. For 429 or 503, check `retry_after` before resuming. A missing delay or status is `NA`.

Run the offline tests from the repository with `testthat::test_local()`.
