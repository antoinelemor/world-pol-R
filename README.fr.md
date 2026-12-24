# [![WorldPol pour R](man/figures/worldpol-r.svg)](https://world-pol.com/?lang=fr)

[English](README.md) · [Guide de l’API](https://world-pol.com/api/v1?lang=fr) · [Demander une clé](https://world-pol.com/acces?lang=fr#api) · [Client Python](https://github.com/antoinelemor/world-pol-python/blob/main/README.fr.md)

WorldPol recueille et conserve chaque jour les publications des responsables politiques et des organisations internationales sur X, Bluesky, Facebook, Instagram, VK et Telegram, ainsi que des articles de sites officiels et de sites personnels. Le client R permet de croiser les publications d’une même personne sur plusieurs réseaux. Il renvoie des tableaux qui précisent notamment son mandat et, le cas échéant, sa circonscription.

## Installer le client

Le paquet nécessite R 4.1 ou une version ultérieure, `curl` et `jsonlite`. Exécutez ces commandes dans un terminal.

```sh
git clone https://github.com/antoinelemor/world-pol-R.git
Rscript -e 'install.packages(c("curl", "jsonlite"), repos = "https://cloud.r-project.org")'
R CMD INSTALL world-pol-R
```

**Accès à l’API.** Choisissez un palier lors de votre [demande d’accès](https://world-pol.com/acces?lang=fr#api). Si vous avez déjà un compte, [demandez une clé pour ce compte](https://world-pol.com/confidentialite?lang=fr&reason=api#contact). Votre clé d’accès sert à vous connecter au site. Le client utilise une clé d’API distincte.

Avant de lancer R, utilisez votre gestionnaire de secrets pour définir la variable d’environnement `WORLDPOL_API_KEY`. Gardez votre clé hors des scripts, des carnets et des fichiers partagés.

## Lire les dernières publications

Cette requête renvoie les cinq dernières publications des membres de l’Assemblée nationale du Québec recensées par WorldPol, tous réseaux confondus.

```r
library(worldpol)

page <- wp_posts(institution = "QC", limit = 5)
publications <- page$data
if (nrow(publications)) {
  print(publications[c("posted_at", "platform", "kind", "text", "url")])
}
```

Le tableau se trouve dans `page$data`. Vérifiez le champ `truncated` avant d’analyser le texte. Le champ `url` donne le lien vers la publication d’origine lorsqu’il est disponible.

## Retrouver une institution ou une personne

Le filtre `country = "CA"` permet de consulter la liste des institutions canadiennes. Le filtre `institution = "CA"` désigne la Chambre des communes et `institution = "QC"`, l’Assemblée nationale du Québec.

```r
institutions <- wp_institutions(country = "CA")$data
if (nrow(institutions)) print(institutions[c("id", "name_fr")])

membres <- wp_people(institution = "QC", limit = 10)$data
if (nrow(membres)) {
  print(membres[1, c("name", "district", "platforms")])
  compte <- wp_posts(person_id = membres$id[1], platform = "bluesky")
  print(compte$data)
}
```

L’identifiant `id` d’une personne dans le répertoire correspond au champ `person_id` de ses publications. Ces deux champs permettent de croiser les données même si la personne utilise des noms de compte différents selon les réseaux.

## Compter les publications par réseau

Combien de fois les membres de l’Assemblée ont-ils publié sur chaque réseau au cours des sept dernières journées complètes ? Les dates correspondent aux jours de publication en temps universel (UTC). Le premier et le dernier jour sont inclus.

```r
acces <- wp_me()
jour <- as.Date(Sys.time(), tz = "UTC")
semaine <- wp_collect(
  "posts", institution = "QC",
  since = jour - 7, until = jour - 1,
  limit = acces$page_size, max_pages = 5
)

table(semaine$data$platform)
if (!is.null(semaine$next_cursor)) {
  message("Décompte partiel. Il reste des pages à consulter.")
}
```

**Quand le décompte est-il complet ?** La fonction `wp_collect()` réunit ici au plus cinq pages dans un seul tableau. Le champ `semaine$pages` indique le nombre de pages lues. Si `semaine$next_cursor` contient une valeur, conservez vos résultats et relancez la même requête avec `cursor = semaine$next_cursor`. Gardez le même compte et les mêmes filtres. La dernière page renvoie `NULL` dans `next_cursor`.

Le décompte inclut les réponses, les citations et les republications. Pour compter uniquement les publications originales, utilisez `subset(semaine$data, kind == "post")` si le tableau contient des lignes. La couverture varie selon les pays et les réseaux. Consultez la [méthode](https://world-pol.com/methode?lang=fr) et les [conditions d’accès](https://world-pol.com/conditions?lang=fr#api).

## Lire les résultats

| Champ | Signification |
| --- | --- |
| `posted_at` | Date et heure de publication |
| `collected_at` | Premier relevé de la publication par WorldPol |
| `updated_at` | Dernier relevé des interactions, le cas échéant |
| `likes`, `replies`, `reposts`, `quotes`, `views` | Un zéro observé vaut `0`. Une mesure absente vaut `NA`. |

Les fonctions `wp_institutions()`, `wp_people()` et `wp_posts()` acceptent `country`, `institution`, `limit` et `cursor`. Les filtres se cumulent. Pour les publications, vous pouvez aussi préciser `person_id`, `platform` (`x`, `bluesky`, `facebook`, `instagram`, `vk`, `telegram`, `official`, `website`), `since` et `until` (objet `Date` ou date au format `AAAA-MM-JJ`). Avec `official`, les publications sont des articles que des sites officiels consacrent à un dirigeant ; avec `website`, des articles tirés du site personnel d’un élu. Le [schéma OpenAPI](https://world-pol.com/api/v1/openapi.json?lang=fr) décrit tous les champs.

## Consulter ses quotas

La fonction `wp_me()` indique votre palier, la date d’expiration de la clé et vos quotas. Chaque page compte pour une requête. Le compteur `used_today` inclut la consultation du quota et revient à zéro à minuit UTC. Par défaut, chaque page contient au plus 20 résultats. Le champ `page_size` indique la taille maximale autorisée pour votre palier.

```r
acces <- wp_me()
acces[c("tier", "expires_at", "per_minute", "page_size")]
acces$daily - acces$used_today
```

<details>
<summary>Comprendre une erreur et reprendre une requête</summary>

```r
tryCatch(
  wp_posts(institution = "QC", limit = 5),
  worldpol_rate_limit = function(e) message("Délai en secondes ", e$retry_after),
  worldpol_error = function(e) message(e$status, " ", e$code, " ", e$retry_after)
)
```

- **400** · Vérifiez les filtres, les dates, le curseur et la taille de la page.
- **401** · Vérifiez que votre clé d’API est active et toujours valide.
- **429** · Vous avez atteint un quota. Patientez avant de reprendre la requête.
- **503** · Le service est temporairement indisponible. Réessayez plus tard.

Pour les codes 429 et 503, respectez le délai `retry_after` en secondes lorsqu’il est indiqué. Un délai ou un statut absent vaut `NA`. Le client ne répète aucune requête automatiquement et ne suit aucune redirection. Le délai d’attente réseau est de 30 secondes par défaut. Pour le modifier, utilisez `wp_posts(timeout = 60)`.

</details>

Dans R, consultez l’aide avec `?wp_posts` ou `?wp_collect`. Pour lancer les tests hors ligne, installez `testthat`, puis exécutez `testthat::test_local()` dans le répertoire du paquet.
