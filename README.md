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

## Collecte des pièces par les clients

1. Réexécutez le contenu de `supabase/schema.sql` dans le SQL Editor Supabase après avoir récupéré cette version. Cela crée les tables privées `client_collection_tokens` et `client_documents`, ainsi que les fonctions RPC nécessaires. Le déploiement GitHub Pages ne modifie pas la base Supabase : cette étape SQL est indispensable avant d’utiliser la collecte.
2. Dans la fiche d’un client, cliquez sur **Lien de collecte client**. Le lien est copié et peut être envoyé par e-mail. Il est valable 7 jours ; générer un nouveau lien invalide les liens précédents du dossier.
3. Le client ouvre `collect.html` avec son jeton, sélectionne les fichiers et les envoie. Formats acceptés : PDF, JPG et PNG, 3 Mo maximum par fichier.
4. Les fichiers reçus apparaissent dans la fiche administrateur avec les boutons **Télécharger** et **Supprimer**. Ils sont stockés dans une table Supabase privée, avec RLS et sans accès direct aux tables depuis le navigateur. Aucun fichier n’est écrit dans le `localStorage`.

Ne commitez jamais les clés Supabase ni le code administrateur.
