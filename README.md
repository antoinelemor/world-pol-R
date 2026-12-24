# [![WorldPol for R](man/figures/worldpol-r.svg)](https://world-pol.com/?lang=en)

[Français](README.fr.md) · [API guide](https://world-pol.com/api/v1?lang=en) · [Request a key](https://world-pol.com/acces?lang=en#api) · [Python client](https://github.com/antoinelemor/world-pol-python)

Each day, WorldPol collects and archives posts by political leaders, legislators and international organisations on X, Bluesky, Facebook, Instagram, VK and Telegram, as well as articles from official sites and personal websites. The R client returns data frames you can join to follow the same person across platforms and identify their office and constituency.

## Install the client

The package requires R 4.1 or later, `curl` and `jsonlite`. Run these commands in a terminal.

```sh
git clone https://github.com/antoinelemor/world-pol-R.git
Rscript -e 'install.packages(c("curl", "jsonlite"), repos = "https://cloud.r-project.org")'
R CMD INSTALL world-pol-R
```

**API access.** Choose an API tier when you [apply for access](https://world-pol.com/acces?lang=en#api). If you already use WorldPol, [request a key for your account](https://world-pol.com/confidentialite?lang=en&reason=api#contact). Your website passkey is for signing in. The client uses a separate API key.

Use a secrets manager to set `WORLDPOL_API_KEY` before starting R. Keep the key out of scripts, notebooks and shared files.

## Read the latest posts

This query retrieves the five most recent posts in the database by members of the National Assembly of Québec, across all platforms.

```r
library(worldpol)

page <- wp_posts(institution = "QC", limit = 5)
posts <- page$data
if (nrow(posts)) {
  print(posts[c("posted_at", "platform", "kind", "text", "url")])
}
```

The result is a data frame in `page$data`. Check `truncated` before analysing the text. The source link in `url` is available when WorldPol can identify the original post.

## Find an institution or a member

Use `country = "CA"` to list institutions in Canada. Use `institution = "CA"` for the House of Commons and `institution = "QC"` for the National Assembly of Québec.

```r
institutions <- wp_institutions(country = "CA")$data
if (nrow(institutions)) print(institutions[c("id", "name_en")])

members <- wp_people(institution = "QC", limit = 10)$data
if (nrow(members)) {
  print(members[1, c("name", "district", "platforms")])
  account <- wp_posts(person_id = members$id[1], platform = "bluesky")
  print(account$data)
}
```

A directory entry’s `id` is the `person_id` on its posts. Use these two fields to join the data, even when the account names differ across platforms.

## Count posts by platform

How often did members of the Assembly post on each platform over the past seven complete days? The dates refer to publication time in UTC. Both dates are inclusive.

```r
access <- wp_me()
today <- as.Date(Sys.time(), tz = "UTC")
week <- wp_collect(
  "posts", institution = "QC",
  since = today - 7, until = today - 1,
  limit = access$page_size, max_pages = 5
)

table(week$data$platform)
if (!is.null(week$next_cursor)) {
  message("Partial count. More pages are available.")
}
```

**When is the count complete?** Here `wp_collect()` combines up to five pages in a single data frame. Check `week$pages` for the number of pages read. If `week$next_cursor` has a value, save the results and repeat the query with `cursor = week$next_cursor`. Keep the same account and filters. The last page returns `NULL` in `next_cursor`.

The count includes replies, quotes and reposts. For a non-empty data frame, use `subset(week$data, kind == "post")` to select only original posts. Coverage varies across countries and platforms. See the [collection method](https://world-pol.com/methode?lang=en) and [access terms](https://world-pol.com/conditions?lang=en#api).

## Read the results

| Field | Meaning |
| --- | --- |
| `posted_at` | When the author published the post |
| `collected_at` | When WorldPol first collected it |
| `updated_at` | When WorldPol last measured engagement, if available |
| `likes`, `replies`, `reposts`, `quotes`, `views` | A measured zero is `0`. A missing measurement is `NA`. |

`wp_institutions()`, `wp_people()` and `wp_posts()` accept `country`, `institution`, `limit` and `cursor`. All filters apply together. For posts, you can also specify `person_id`, `platform` (`x`, `bluesky`, `facebook`, `instagram`, `vk`, `telegram`, `official`, `website`), `since` and `until` (a `Date` or `YYYY-MM-DD`). With `official`, posts are articles that official sites publish about a leader; with `website`, they are articles from an elected official’s personal website. See the [OpenAPI schema](https://world-pol.com/api/v1/openapi.json?lang=en) for all fields.

## Check your limits

`wp_me()` reports your tier, expiry date and request limits. Each page uses one request. Checking your access also counts towards `used_today`. The daily count resets at midnight UTC. Pages default to 20 records and can hold up to `page_size` records.

```r
access <- wp_me()
access[c("tier", "expires_at", "per_minute", "page_size")]
access$daily - access$used_today
```

<details>
<summary>Handle errors and resume a query</summary>

```r
tryCatch(
  wp_posts(institution = "QC", limit = 5),
  worldpol_rate_limit = function(e) message("Retry delay in seconds ", e$retry_after),
  worldpol_error = function(e) message(e$status, " ", e$code, " ", e$retry_after)
)
```

- **400** · Check the filters, dates, cursor and page size.
- **401** · Check that your API key is active and has not expired.
- **429** · You have reached a request limit. Wait before resuming.
- **503** · The service is temporarily unavailable. Try again later.

For 429 and 503, respect `retry_after` in seconds when supplied. A missing delay or status is `NA`. The client does not retry automatically or follow redirects. The default timeout is 30 seconds. To change it, use `wp_posts(timeout = 60)`.

</details>

In R, use `?wp_posts` or `?wp_collect` for help. To run the offline tests, install `testthat` and run `testthat::test_local()` in the package directory.
