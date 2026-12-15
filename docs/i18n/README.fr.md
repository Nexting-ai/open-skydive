<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <strong>Français</strong> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Offrez les capacités de Skydive à tout agent IA.</p>

OpenSkydive est un projet indépendant sans affiliation avec OpenAI.

OpenSkydive est une alternative open source à OpenAI Skydive. Utilisez des commandes locales ou choisissez votre modèle de vision. Vérifiez la cible avant de cliquer et changez de consigne en pleine saisie.

<p align="center">
  <img src="../floating-en.gif" width="760" alt="Un client de test local simule Claude Code. Le rendez-vous passe de jeudi à vendredi avant l’envoi.">
  <br><sub><a href="https://github.com/Nexting-ai/open-skydive/tree/codex/skydive-localized-preview">Aperçu de la version en développement</a> · Un client de test local simule Claude Code. Le rendez-vous passe de jeudi à vendredi avant l’envoi.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/floating-en.mp4">English MP4</a> · <a href="https://nexting-ai.github.io/open-skydive/floating-zh.mp4">中文 MP4</a>
</p>

La version 0.2.0 ne propose pas encore de serveur MCP ni d’interface en ligne de commande pour piloter le Mac depuis un agent externe. [État des intégrations en anglais](../../README.md#bring-your-own-agent)

L’app propose huit langues, dont le chinois simplifié et traditionnel. Choisissez la langue dans **Réglages Système → Général → Langue et région → Applications**, puis relancez OpenSkydive.

[Architecture et organisation du code source (en anglais)](../../README.md#architecture)

## Compiler l’application

Il vous faut macOS 14 ou une version ultérieure, Swift 6 et le SDK macOS. L’essai au clavier se fait sans compte, sans clé API et sans autorisation d’enregistrer l’écran.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Essayer le bureau virtuel

Dans le premier onglet, **Essai**, saisissez `point to todo` et appuyez sur Entrée. Le pointeur bleu se déplace vers la tâche. Saisissez `click todo` pour la cocher.

Cliquez sur **Note longue**, puis sur **Cliquer sur Focus** pendant la saisie. La note reste inachevée et seul l’interrupteur virtuel change d’état. Cliquez sur **Réinitialiser** pour recommencer.

## Repérer un bouton sur l’écran principal

Dans un autre terminal, exécutez `Support/test-window` à la racine du projet. Laissez le bouton **Activate** bien visible.

1. Dans **Direct → Commandes locales**, cliquez sur **Autoriser la lecture · Aperçu seul**. Saisissez `指向 Activate`. Si le libellé est unique, un cercle apparaît autour du bouton.
2. Pour tester un vrai clic, cliquez sur **Arrêter**, passez à la fenêtre de test puis revenez à l’assistant. Cochez **Autoriser les clics et saisies réels pour cette session**, démarrez la session et vérifiez l’application ciblée.
3. Saisissez `点击 Activate`, vérifiez la position et cliquez sur **Confirmer cette étape**. Quand **已点击** apparaît, saisissez `输入 Sky42` et confirmez à nouveau. Le terminal devrait afficher `matched`.

Chaque session est limitée à deux minutes ou six actions. Cliquez sur **Arrêter** ou appuyez sur Échap si l’assistant est au premier plan. L’arrêt ne peut annuler les clics, les saisies ou les requêtes déjà envoyées.

## Autorisations et confidentialité

L’aperçu nécessite l’autorisation d’enregistrer l’écran. Les clics et la saisie exigent aussi l’autorisation d’accessibilité. La dictée nécessite le microphone et la reconnaissance vocale sur l’appareil dans la langue du système. En mode direct, les commandes locales utilisent des verbes chinois et reconnaissent les libellés en chinois simplifié et en anglais.

Les commandes locales fonctionnent hors ligne. Pour utiliser un modèle de vision, sélectionnez **Direct → Vision en continu**. Indiquez l’URL complète de Chat Completions, le nom du modèle et, si nécessaire, un jeton. Avant de cliquer sur **Envoyer cette image**, vérifiez le destinataire et la capture de l’écran principal entier. Le service reçoit cette image, la consigne et l’historique des actions, qui peut contenir du texte saisi. Chaque envoi et chaque action demandent une confirmation distincte.

## Temps de réaction au carré bleu

Chaque clic réussi fait apparaître un nouveau carré bleu. À gauche, un modèle le repère. À droite, seule la couleur compte. Ces temps ne sont pas directement comparables et ne mesurent pas les performances d’OpenSkydive.

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

| Source | Système | Temps de réaction moyen |
| --- | --- | ---: |
| Démo OpenAI | ChatGPT Computer Use | 4 656 ms |
| Démo OpenAI | Skydive Default | 276 ms |
| Démo OpenAI | Skydive Fastest | 178 ms |
| Test local | Nexting MCP | 203,20 ms |
| Test local | Cua Driver | 117,91 ms |
| Test local | Nexting Realtime | 26,43 ms |

Les moyennes sur 60 secondes affichées à la fin de la vidéo d’OpenAI incluent le temps de décision du modèle. Sur le même Mac, les trois tests ont suivi la même séquence sur une grille de 16 × 16 cases. Après trois essais, nous avons mesuré le délai moyen entre l’envoi de la commande de dessin et la réception du clic correct par la fenêtre.

Nexting MCP a détecté une intervention manuelle et s’est arrêté après 26,47 s (130 clics réussis). En 60 s, Cua Driver et Nexting Realtime ont enregistré respectivement 507 et 2 237 clics réussis. [Méthode et données](https://nexting-ai.github.io/open-skydive/blue-grid/)

## Loin du Mac

[Pilotez Codex ou Claude Code depuis votre téléphone avec Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_fr). Ce produit indépendant ne reprend pas les sessions OpenSkydive.

[Connexion des modèles en anglais](../GUIDE.md#connect-a-vision-model) · [Développement et tests en anglais](../ARCHITECTURE.md#development) · [Licence MIT](../../LICENSE)
