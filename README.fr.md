# WorldPol pour R

[English](README.md) · [Documentation de l’API](https://world-pol.com/api/v1?lang=fr) · [Demander un accès](https://world-pol.com/acces?lang=fr)

WorldPol rattache les publications sur X, Bluesky, Facebook et Instagram aux responsables politiques et aux organisations internationales qui en sont les auteurs. Le client R fournit les données sous forme de tableaux qu’on peut croiser par personne ou par institution.

## Installation

Si vous avez accès au dépôt, lancez les commandes suivantes dans un terminal. Le paquet nécessite R 4.1 ou une version ultérieure, curl et jsonlite.

```sh
git clone git@github.com:antoinelemor/world-pol-R.git
Rscript -e 'install.packages(c("curl", "jsonlite"), repos = "https://cloud.r-project.org")'
R CMD INSTALL world-pol-R
```

Avant de lancer R, utilisez votre gestionnaire de secrets pour renseigner la variable d’environnement `WORLDPOL_API_KEY`. La clé API est distincte de la clé d’accès qui sert à vous connecter au site. Ne l’inscrivez jamais dans vos scripts, vos carnets, votre historique ou les résultats partagés.

```r
library(worldpol)
acces <- wp_me()
acces[c("tier", "daily", "used_today", "page_size")]
```

## Que publient les membres de la Chambre des communes du Canada ?

Le filtre `country = "CA"` sélectionne le Canada. Le filtre `institution = "CA"` cible la Chambre des communes. Le champ `id` d’une personne dans le répertoire correspond au champ `person_id` de ses publications.

```r
institutions <- wp_institutions(country = "CA")$data
if (nrow(institutions)) institutions[c("id", "name_fr")]

personnes <- wp_people(institution = "CA", limit = 10)$data
if (nrow(personnes)) {
  publications <- wp_posts(person_id = personnes$id[1])$data
  if (nrow(publications)) print(publications[c("posted_at", "platform", "url")])
}
```

Pour compter les publications par réseau, cet exemple retient les sept dernières journées complètes en temps universel (UTC). Il lit cinq pages au maximum et indique si le décompte est partiel.

```r
jour <- as.Date(Sys.time(), tz = "UTC")
semaine <- wp_collect("posts", institution = "CA", since = jour - 7,
                      until = jour - 1, limit = acces$page_size, max_pages = 5)
table(semaine$data$platform)
if (!is.null(semaine$next_cursor)) message("Décompte partiel. D’autres pages suivent.")
```

## Paramètres

| Fonction | Résultat |
| --- | --- |
| `wp_me()` | Niveau d’accès, quotas, utilisation et date d’expiration |
| `wp_institutions()` | Codes, noms bilingues et effectifs au répertoire |
| `wp_people()` | Personnes et organisations, mandats et réseaux |
| `wp_posts()` | Publications, liens, dates et mesures disponibles |

Les trois listes acceptent `country`, `institution`, `limit` et `cursor`. Les filtres se cumulent. La fonction `wp_posts()` accepte aussi `person_id`, `platform` (`x`, `bluesky`, `facebook`, `instagram`), `since` et `until` (dates UTC inclusives au format `AAAA-MM-JJ` ou objets `Date`). Chaque page contient au plus 20 résultats par défaut.

Les fonctions de lecture et `wp_collect()` fournissent le tableau dans `$data`, le nombre de pages lues dans `$pages` et le curseur dans `$next_cursor`. Pour poursuivre, passez ce dernier à `cursor`, avec les mêmes filtres et le même compte. La valeur `NULL` indique la dernière page.

Une mesure absente prend la valeur `NA`. Un zéro observé prend la valeur `0`. Le champ `truncated` indique si le texte est incomplet. La couverture varie selon les pays et les réseaux. Consultez la [méthode](https://world-pol.com/methode?lang=fr) et les [conditions d’accès](https://world-pol.com/conditions?lang=fr).

## Quotas et erreurs

Chaque page utilise une requête. Le client ne suit aucune redirection et ne répète aucune requête automatiquement. Le délai d’attente par défaut est de 30 secondes par requête. Pour le modifier, utilisez par exemple `timeout = 60`. Pour une longue collecte, enregistrez les résultats et le curseur après chaque page.

```r
tryCatch(
  wp_posts(country = "CA", platform = "bluesky"),
  worldpol_rate_limit = function(e) message("Délai en secondes ", e$retry_after),
  worldpol_error = function(e) message(e$status, " ", e$code)
)
```

Le code HTTP 400 signale un problème de filtre, de taille de page ou de curseur. Pour une erreur 401, vérifiez la clé et sa date d’expiration. Pour une erreur 429 ou 503, consultez `retry_after` avant de reprendre. Un délai ou un statut HTTP absent prend la valeur `NA`.

Lancez les tests hors ligne avec `testthat::test_local()` dans le dossier du dépôt.
