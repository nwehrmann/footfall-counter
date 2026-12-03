# Library Footfall Counter

A shared tap counter for footfall in front of the library: people who go in, come out or walk past, counted per time slot.

- **Website:** https://nwehrmann.github.io/footfall-counter/
- **Hosting:** GitHub Pages serves the files in this repo.
- **Data:** a Supabase database stores the slots and counts (`setup.sql` creates it).

On a phone, open the link and choose "Add to Home Screen" to use it like an app.

## Final data clean-up (December 2026)

1. `migration-7-cleanup.sql`: corrections log, schedule links, notes, café desk research. Run once in Supabase → SQL Editor.
2. `migration-8-confirmed.sql`: BSL session merge, Rishi's slot ends, Q10. Fill in the three answers at the top, then run once.

Every change is written to the record's Notes and to the `corrections` table, which the Excel export shows as the "Corrections" sheet. No tap rows are deleted.
