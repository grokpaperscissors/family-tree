# family-tree

A private family tree with large, easy-to-read text, photos and memories.

- `index.html`: the whole app (static, no build step). Host it anywhere, e.g. Netlify.
- `setup.sql`: Supabase tables, access rules and private file storage. Put your email on the marked line and run it in the SQL Editor.

Only emails listed under **Who can see** can read or change anything. Keep **Confirm email** switched on in Supabase Authentication.
