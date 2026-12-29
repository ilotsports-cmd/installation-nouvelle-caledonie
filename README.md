# Cap Nouméa

Site vitrine et back-office de gestion des dossiers clients.

## Mise en ligne avec Supabase

1. Créez un projet Supabase.
2. Dans le SQL Editor de Supabase, exécutez le contenu de `supabase/schema.sql`.
3. Dans le même SQL Editor, configurez le code administrateur avec au moins 8 caractères :

   ```sql
   select public.set_initial_admin_code('VOTRE_CODE_FORT');
   ```

   Remplacez `VOTRE_CODE_FORT` par votre code. Ne le commitez pas.
4. Dans GitHub, ouvrez **Settings > Secrets and variables > Actions** et ajoutez les secrets :
   - `SUPABASE_URL` : URL du projet Supabase, par exemple `https://xxxx.supabase.co`
   - `SUPABASE_ANON_KEY` : clé anon du projet Supabase
5. Dans GitHub, ouvrez **Settings > Pages** et choisissez **GitHub Actions** comme source de deployment.
6. Poussez sur la branche `vibe/site-vitrine-80000`. Le workflow injecte la configuration dans `index.html` puis déploie le site.

Le formulaire client appelle la fonction Supabase `create_lead`. Le back-office appelle `list_dossiers`, `update_dossier` et `delete_dossier` avec le code administrateur. Supabase contient les dossiers ; le `localStorage` du navigateur sert uniquement de cache local.

Ne commitez jamais les clés Supabase ni le code administrateur.
