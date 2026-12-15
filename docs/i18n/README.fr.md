<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <strong>Français</strong> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Offrez les capacités de Skydive à tout agent IA.</p>

OpenSkydive est un projet indépendant sans affiliation avec OpenAI.

OpenSkydive est une alternative open source à OpenAI Skydive. Utilisez des commandes locales ou choisissez votre modèle de vision. Vérifiez la cible avant de cliquer et changez de consigne en pleine saisie.

La version 0.2.0 ne propose pas encore de serveur MCP ni d’interface en ligne de commande pour piloter le Mac depuis un agent externe. [État des intégrations en anglais](../../README.md#bring-your-own-agent)

Ce prototype est écrit en Swift et SwiftUI. L’interface est en chinois simplifié. Les libellés ci-dessous reprennent ceux de l’application pour vous aider à vous repérer.

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

OpenAI utilise un modèle, les essais locaux détectent une couleur. Ces temps ne sont pas comparables et ne mesurent pas les performances d’OpenSkydive. [Méthode et données](https://ericshang98.github.io/open-skydive/blue-grid/)

[Architecture et organisation du code source (en anglais)](../../README.md#architecture)

## Compiler l’application

Il vous faut macOS 14 ou une version ultérieure, Swift 6 et le SDK macOS. L’essai au clavier se fait sans compte, sans clé API et sans autorisation d’enregistrer l’écran.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Essayer le bureau virtuel

Dans le premier onglet, **实时演练** (entraînement), saisissez `point to todo` et appuyez sur Entrée. Le pointeur bleu se déplace vers la tâche. Saisissez `click todo` pour la cocher.

Cliquez sur **写长便签** (rédiger une longue note), puis sur **点击专注** (activer Concentration) pendant la saisie. La note reste inachevée et seul l’interrupteur virtuel change d’état. Cliquez sur **重置** pour recommencer.

<p align="center"><img src="../practice-demo.gif" width="310" alt="Une nouvelle consigne interrompt la saisie d’une note et active le mode Concentration sur le bureau virtuel."></p>

## Repérer un bouton sur l’écran principal

Dans un autre terminal, exécutez `Support/test-window` à la racine du projet. Laissez le bouton **Activate** bien visible.

1. Dans **实时协作 → 本机口令**, cliquez sur **同意读取主屏 · 仅预览** (aperçu uniquement). Saisissez `指向 Activate`. Si le libellé est unique, un cercle apparaît autour du bouton.
2. Pour tester un vrai clic, cliquez sur **停止**, passez à la fenêtre de test puis revenez à l’assistant. Cochez **本次允许真实点击和打字**, démarrez la session et vérifiez l’application ciblée.
3. Saisissez `点击 Activate`, vérifiez la position et cliquez sur **确认执行这一步** (confirmer cette étape). Quand **已点击** apparaît, saisissez `输入 Sky42` et confirmez à nouveau. Le terminal devrait afficher `matched`.

Chaque session est limitée à deux minutes ou six actions. Cliquez sur **停止** ou appuyez sur Échap si l’assistant est au premier plan. L’arrêt ne peut annuler les clics, les saisies ou les requêtes déjà envoyées.

## Autorisations et confidentialité

L’aperçu nécessite l’autorisation d’enregistrer l’écran. Les clics et la saisie exigent aussi l’autorisation d’accessibilité. La dictée nécessite le microphone et la reconnaissance vocale sur l’appareil dans la langue du système. En mode direct, les commandes locales utilisent des verbes chinois et reconnaissent les libellés en chinois simplifié et en anglais.

Les commandes locales fonctionnent hors ligne. Pour utiliser un modèle de vision, sélectionnez **实时协作 → 流式视觉模型**. Indiquez l’URL complète de Chat Completions, le nom du modèle et, si nécessaire, un jeton. Avant de cliquer sur **同意发送这一张**, vérifiez le destinataire et la capture de l’écran principal entier. Le service reçoit cette image, la consigne et l’historique des actions, qui peut contenir du texte saisi. Chaque envoi et chaque action demandent une confirmation distincte.

## Loin du Mac

[Pilotez Codex ou Claude Code depuis votre téléphone avec Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_fr). Ce produit indépendant ne reprend pas les sessions OpenSkydive.

[Connexion des modèles en anglais](../GUIDE.md#connect-a-vision-model) · [Développement et tests en anglais](../ARCHITECTURE.md#development) · [Licence MIT](../../LICENSE)
