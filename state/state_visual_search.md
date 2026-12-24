# STATE: Visual Search Integration (Flutter + Rails API)

- **Date:** 2026-12-24
- **Projects:** `findway_mobile` (Flutter / BLoC / Dio) + `app_search` (Ruby on Rails API)
- **Domains:** `things`, `animals` (`people` excluded)
- **Status:** Integrated & static-checked (`flutter analyze lib/features/search/` -> `No issues found!`)

---

## 1. Quick Bootstrap Prompt (for a new chat)

> Работаем с `findway_mobile` + `app_search`. Контекст Visual Search зафиксирован в `state/state_visual_search.md`.
> Интеграция для `things` и `animals` уже завершена (9 файлов во Flutter + `Api::V1::FiltersController#index` в Rails).
> Задача на эту сессию: <ОПИШИ ЗАДАЧУ, например: добавить новые subtypes в `things`>.

---

## 2. Backend Contract (`app_search`)

### 2.1 Route & Endpoint
- **Route name:** `api_v1_visual_search`
- **Method & Path:** `POST (/:locale)/api/v1/visual_search(.:format)`
- **Controller:** `api/v1/visual_searches#create`
- **Supported locales:** `en|uk|pl|nl|de|be|fr|it|es|cs|sk|ro|pt|be_nl|be_fr|be_de|ca|us|mx`
- **Headers:** `Accept: application/json`
- **Content-Type:** `multipart/form-data`

### 2.2 Request Payload
| Field | Type | Constraints |
|---|---|---|
| `domain` | `String` | `things` or `animals` |
| `subtype` | `String` | Current allowlist in Section 4 |
| `image` | `File` | `.jpg`, `.jpeg`, `.png`, `.webp`; max 10 MB |

### 2.3 Response Handling
- **HTTP `200..299`:**
  - `status`: `"ok"` (anything else -> `no_object_detected` notice with `%{status}`)
  - `metric`: optional `String` saved into `SearchSuccess.visualSearchMetric`
  - `results`: `List<dynamic>` of listing maps compatible with `ArticleCard` (`id`, `category`, `title`, `image_url` / `images_urls` / `images` / `photos`, `choice_label`)
- **Non-2xx (`401`, `422`, `429`, `502`, `503`, `504`):**
  - Thrown as `DioException(type: DioExceptionType.badResponse)` in `SearchRemoteDataSourceImpl`.
  - If `response.data['error']` exists in `visual_search.errors`, shows localized error.
  - Otherwise falls back to `request_failed` (`%{status}`) or `network_error`.

### 2.4 Translations Delivery (`app/controllers/api/v1/filters_controller.rb`)
- For `params[:category]` in `%w[things animals]`, `I18n.t("shared.visual_search", ...)` is attached as a **nested** hash at `ui_translations["visual_search"]` (not passed through `flatten_hash`, preventing key collisions in `subtypes.*` and `errors.*`).
- Verified: `ruby -c app/controllers/api/v1/filters_controller.rb` -> `Syntax OK`.

---

## 3. Flutter Architecture (`findway_mobile`)

### 3.1 File Inventory (9 files)
| Status | Path | Responsibility |
|---|---|---|
| M | `lib/features/search/domain/repositories/search_repository.dart` | Declares `Future> visualSearch({imagePath, domain, subtype, locale})` |
| M | `lib/features/search/data/datasources/search_remote_data_source.dart` | Calls `POST /$locale/api/v1/visual_search` via `Dio` `FormData` + `MultipartFile.fromFile` |
| M | `lib/features/search/data/repositories/search_repository_impl.dart` | Proxies `visualSearch(...)` to `remoteDataSource` |
| M | `lib/features/search/presentation/bloc/search_event.dart` | Adds `PerformVisualSearch(imagePath, domain, subtype)` and `ResetVisualSearch()` |
| M | `lib/features/search/presentation/bloc/search_state.dart` | Extends `SearchSuccess` with `isVisualSearch`, `visualSearchSubtype`, `visualSearchMetric`, `visualSearchNotice` |
| M | `lib/features/search/presentation/bloc/search_bloc.dart` | Registers handlers; keeps regular feed cache, pagination, filters, and selected values untouched |
| M | `lib/features/search/presentation/widgets/search_results_grid.dart` | Adds `bool showPagination = true` to hide `PaginationBar` in visual search mode |
| A | `lib/features/search/presentation/widgets/visual_search_sheet.dart` | Bottom sheet: `ImagePicker` (camera/gallery), subtype `ChoiceChip`, format & 10 MB validation |
| M | `lib/features/search/presentation/pages/search_page.dart` | Button next to `IndexMapWidget` (`things`/`animals` only), hides map in visual search mode, reset bar, `SnackBar` for `visualSearchNotice` |

### 3.2 `SearchBloc` State Rules
1. `_onPerformVisualSearch`:
   - Increments `_resultId` to drop stale responses.
   - Emits `ResultsLoading` using current `_cachedResults`.
   - Does **not** overwrite `_cachedResults`, `_cachedFilters`, `_selectedValues`, `_currentPage`, `_lastPage`, or `_totalCount`.
   - On `status == 'ok'` and non-empty `results`: emits `SearchSuccess(vsResults, isVisualSearch: true, currentPage: 1, lastPage: 1, totalCount: vsResults.length, visualSearchSubtype: event.subtype, visualSearchMetric: data['metric']?.toString())`.
   - On `status != 'ok'`, empty `results`, `DioException`, or other error: restores `_cachedResults` with `isVisualSearch: false` and `visualSearchNotice: message`.
2. `_onResetVisualSearch`:
   - Immediately emits `SearchSuccess(_cachedResults, ..., isVisualSearch: false)` with original pagination.
   - No extra HTTP request to `/api/v1/search`.

### 3.3 UI Behavior
- Button visibility: `supportsVisualSearch = _localActiveCategory == 'things' || _localActiveCategory == 'animals'`.
- Placement: directly above `IndexMapWidget` inside `CustomScrollView`.
- When `isVisualSearch == true`:
  - `IndexMapWidget` is hidden (API has no `lat`/`lng`).
  - Reset bar displays `vsTr['title']` + `vsTr['clear']`.
  - `SearchResultsGrid` receives `showPagination: false`.
- Client-side checks in `VisualSearchSheet`:
  - Allowed extensions: `.jpg`, `.jpeg`, `.png`, `.webp`.
  - Max size: `10 * 1024 * 1024` bytes (10 MB).

---

## 4. Current Domains & Subtypes

Source of truth on Flutter side: `VisualSearchSheet.subtypesForDomain(String domain)`.

- **`things`:** `bicycle`, `motorcycle`, `bag`, `jewelry`
- **`animals`:** `dog`, `cat`, `horse`

---

## 5. Localization Keys (`shared.visual_search`)

Present across all 18 locale YAML files in `app_search`:

- **UI:** `button`, `title`, `close`, `category_label`, `formats_hint`, `paste_hint`, `dropzone_hint`, `pasted_image`, `clear`, `submit`, `analyzing`
- **Notices:** `no_object_detected` (`%{status}`), `no_matches`, `unsupported_format`, `file_too_large`, `request_failed` (`%{status}`), `network_error`
- **`subtypes`:** `bicycle`, `motorcycle`, `bag`, `jewelry`, `dog`, `cat`, `horse`
- **`errors`:** `visual_search_disabled`, `invalid_image_error`, `unsupported_category_error`, `capacity_exceeded`, `inference_timeout`, `visual_search_unavailable`, `rate_limit_exceeded`

---

## 6. V1 Boundaries / Known Deferrals

- `ArticleCard` is unchanged: `visualSearchMetric` / `score` badge is not rendered in v1.
- No pre-flight auth check before opening `VisualSearchSheet`; HTTP `401` surfaces as a `SnackBar` without clearing the feed.
- Camera/Gallery button labels inside `VisualSearchSheet` are literal `'Camera'` / `'Gallery'` (no YAML keys yet).
- Reset banner text reuses `title` + `clear`.

---

## 7. Checklist: Adding New Subtypes or Domains

1. **New subtype (existing domain):**
   - `app_search`: add key under `shared.visual_search.subtypes` in all 18 locale YAML files.
   - `app_search`: update backend subtype allowlist / ML pipeline routing.
   - `findway_mobile`: add string to `VisualSearchSheet.subtypesForDomain(domain)`.
   - `SearchBloc`, `SearchRepository`, `SearchRemoteDataSource`, `SearchPage` require no changes.
2. **New domain:**
   - `app_search`: extend `%w[things animals]` in `app/controllers/api/v1/filters_controller.rb`.
   - `findway_mobile`: update `supportsVisualSearch` in `search_page.dart`.
   - `findway_mobile`: add branch in `VisualSearchSheet.subtypesForDomain(domain)`.
3. **Verify:**
   - `flutter analyze lib/features/search/`
   - `ruby -c app/controllers/api/v1/filters_controller.rb`
   - `bundle exec rails routes | grep visual_search`
