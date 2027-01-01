# The Grand Table

The app is a static webpage. `index.html` is the GitHub Pages entry point; `docs/index.html` is kept in sync for deployments that publish the `docs` folder.

## Supabase setup

The `Apply Supabase migrations` workflow applies files in `supabase/migrations` whenever migration/configuration changes reach `main`. Add these Actions secrets to the repository before merging:

- `SUPABASE_ACCESS_TOKEN`
- `SUPABASE_DB_PASSWORD`
- `SUPABASE_PROJECT_ID`

The migration creates a public read-only verified-game catalog, restricts catalog writes and account-save inspection to accounts listed in `public.mods`, and provides the moderator membership check used by the page.

Moderators verify games from the inspection panel. Verified game definitions are then available to every signed-in player from the shared catalog. Custom sleeves remain personal and are applied only to verified games owned by the signed-in player.
