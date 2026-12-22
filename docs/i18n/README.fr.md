<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <strong>Français</strong> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Pilotez votre Mac à la voix avec votre agent habituel.</h2>

Avec [Skydive](https://openai.com/index/meet-skydive/), le modèle de ChatGPT reçoit en continu la voix et la vidéo du bureau. Vous pouvez [changer de consigne en cours de route](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). OpenSkydive est un projet open source indépendant qui ajoute la voix et le contrôle du Mac à vos conversations. Par défaut, Codex et Claude Code reçoivent la transcription locale et des captures ponctuelles.

[Configurer le Mac](#mac) · [TypeScript](../../Runtime/README.md) · [Connecter votre agent](../integrate.md) · [Essayer Omni hors ligne](../../research/omni/README.md) · [Linux + H200](../../research/omni/DEPLOY.md) · [Tests Skydive](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Choisir les montagnes, centrer le titre et lancer le diaporama.">
</p>

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [Détails de la démo](../voice-demo.md)<br>
<sub>Une commande vocale, trois clics dans une app de test Mac. Voix de synthèse et client local à base de règles.</sub>

## Mac

Il vous faut macOS 14 ou une version ultérieure, Swift 6 et le SDK macOS. L’essai au clavier se fait sans compte, sans clé API et sans autorisation d’enregistrer l’écran.

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Ouvrez l’espace de travail avec ⌘1. Dans **Essai**, choisissez **Écrire une note**, puis **Cocher la tâche** pendant la saisie. Le texte reste visible et la tâche virtuelle est cochée.

Les **Actions rapides** sont activées par défaut. Avec votre autorisation d’accès au bureau, une consigne visuelle peut transmettre immédiatement tout l’écran principal et les commandes visibles au fournisseur du modèle. Modifiez cette option dans **Voix** avant d’activer le micro. Cliquez sur **Révoquer** pour continuer à parler sans partager le bureau.

Cliquez sur le nom de l’agent dans la barre flottante et choisissez une [conversation sans tâche en cours](../session-link.md#in-the-floating-bar) dans Codex ou Claude Code. Activez le micro et dictez votre demande. Si macOS le demande, autorisez l’enregistrement de l’écran et l’accès aux fonctions d’accessibilité. Cliquez de nouveau sur le micro pour terminer. Les actions déjà effectuées restent en place.

## Connecter votre agent

Intégrez le [module TypeScript expérimental](../../Runtime/README.md) à votre session. Fournissez les transcriptions partielles et les captures autorisées pour que votre modèle révise le plan pendant que vous parlez. Une fois le texte définitif reçu, votre agent doit revérifier les autorisations, la fenêtre active et la cible avant d’agir, puis enregistrer le résultat.

À la racine du projet, lancez cet exemple hors ligne avec Node.js 22.18 ou une version ultérieure. Il écarte le bleu et clique uniquement sur le bouton vert virtuel.

```sh
node --experimental-strip-types Runtime/example.ts
```

Avec l’application Mac, intégrez les outils de contrôle du Mac via [MCP](../integrate.md). Pour recevoir le son en direct, votre client doit prendre en charge [l’extension ACP](../live-agent.md). Les aperçus JPEG nécessitent une autorisation distincte. Le traitement continu dépend de votre moteur d’inférence.

[Architecture](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## Essayer Omni hors ligne

Omni est un prototype indépendant de l’application Mac. À la racine du projet, utilisez Python 3.11 ou une version ultérieure pour rejouer une correction enregistrée sur un pavé numérique virtuel. Cette étape ne nécessite ni GPU ni poids du modèle.

```sh
cd research/omni
python3 -m openskydive_omni demo
```

Le modèle est passé du 6 au 7, puis a de nouveau appuyé sur le 7 après « stop ». Lors d’une relecture distincte, le mécanisme d’arrêt local a bloqué ce second appui. Pour [tester Qwen2.5-Omni avec vos données](../../research/omni/DEPLOY.md), utilisez Linux avec un GPU H200.

## Tests Skydive

[OpenAI](https://openai.com/index/meet-skydive/) mesure le délai entre l’apparition d’une nouvelle information à l’écran et le clic correct. Omni mesure le délai entre la fin de la parole et l’appui sur une touche virtuelle. Ces durées ne sont pas directement comparables. [Méthode et limites](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive).

## Loin du Mac

[Pilotez Codex ou Claude Code depuis votre téléphone avec Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_fr). Ce produit indépendant ne reprend pas les sessions OpenSkydive.

[Connexion des modèles en anglais](../GUIDE.md#connect-a-vision-model) · [Développement et tests en anglais](../ARCHITECTURE.md#development) · [Licence MIT](../../LICENSE)
