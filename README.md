# The Grand Table

The app is a static webpage. `index.html` is the GitHub Pages entry point; `docs/index.html` is kept in sync for deployments that publish the `docs` folder.

## Supabase setup

The `Apply Supabase migrations` workflow applies files in `supabase/migrations` whenever migration/configuration changes reach `main`. Add these Actions secrets to the repository before merging:

- `SUPABASE_ACCESS_TOKEN`
- `SUPABASE_DB_PASSWORD`

The Supabase migrations create the shared verified-game catalog and pending-submission queue, along with the RPCs the page uses to submit, review, list, open, and remove games. Anyone can read approved game data; only the game owner can submit it, and only accounts listed in `public.mods` can review or remove another creator's game. Submissions and account-save inspection are not directly readable by other players.

The GitHub Actions workflow applies migrations on pushes to `main`. If the workflow cannot connect because `SUPABASE_DB_PASSWORD` is incorrect, apply the SQL files in `supabase/migrations` in filename order using the Supabase SQL Editor, then refresh the page. Moderators verify games from the inspection panel; verified game definitions are stored in `public.verified_games` and can be listed and opened from other devices. Custom sleeves remain personal and are applied only to verified games owned by the signed-in player.
