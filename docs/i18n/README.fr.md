<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <strong>Français</strong> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

## Le modèle peut-il changer de décision pendant que vous parlez ?

Dans l’expérience Omni d’OpenSkydive, nous avons modifié le moment où **Qwen2.5-Omni-7B** lance ses prédictions. Nous avons gardé les mêmes poids, sans réentraîner le modèle. À mesure que le son arrive et que l’image change, le modèle révise la touche proposée. La frappe attend la confirmation de la fin de la parole.

[Code d’inférence et API Python](../../research/omni/README.md) · [Déploiement sous Linux avec un H200](../../research/omni/DEPLOY.md) · [Données et méthode](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [Connecter votre agent](../integrate.md) · [Configurer le Mac](#mac)

Sur un seul H200, nous avons répété trois fois la même séquence de quatre consignes en mandarin de synthèse, espacées de 800 ms. Pour les consignes 2 à 4, le délai va de la fin de parole annotée à la frappe correcte sur un pavé numérique virtuel. Avec les mêmes images, **3/9** frappes ont respecté le seuil de 170 ms en envoyant la phrase entière à la fin de la parole, contre **9/9** en flux continu.

Dans un test distinct, le modèle en flux continu a suivi **3/3** corrections. Il a obéi à **0/3** ordres d’arrêt donnés séparément, avec une frappe de trop à chaque fois. Nous n’avons pas testé un bureau réel ni effectué de comparaison directe avec [Skydive](https://openai.com/index/meet-skydive/).

## Recalculer les résultats hors ligne

Python 3.11 ou une version ultérieure suffit pour analyser les événements enregistrés. Cette commande ne relance pas le modèle et ne nécessite ni GPU ni poids du modèle.

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## Connecter votre agent

Intégrez le [module TypeScript expérimental](../../Runtime/README.md) à votre session. Fournissez les transcriptions partielles et les captures autorisées pour que votre modèle révise le plan pendant que vous parlez. Une fois le texte définitif reçu, votre agent doit revérifier les autorisations, la fenêtre active et la cible avant d’agir, puis enregistrer le résultat.

Avec l’application Mac, intégrez les outils de contrôle du Mac via [MCP](../integrate.md). Pour recevoir le son en direct, votre client doit prendre en charge [l’extension ACP](../live-agent.md). Les aperçus JPEG nécessitent une autorisation distincte. Le traitement continu dépend de votre moteur d’inférence.

## Mac

L’application Mac fonctionne indépendamment de l’expérience Omni. Par défaut, Codex et Claude Code reçoivent la transcription locale et les captures d’écran fournies par les outils. Il vous faut macOS 14 ou une version ultérieure, Swift 6 et le SDK de macOS.

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Les **Actions rapides** sont activées par défaut. Avec votre autorisation d’accès au bureau, une consigne visuelle peut transmettre immédiatement tout l’écran principal et les commandes visibles au fournisseur du modèle. Modifiez cette option dans **Voix** avant d’activer le micro. Cliquez sur **Révoquer** pour continuer à parler sans partager le bureau.

Cliquez sur le nom de l’agent dans la barre flottante et choisissez une [conversation sans tâche en cours](../session-link.md#in-the-floating-bar) dans Codex ou Claude Code. Activez le micro et dictez votre demande. Si macOS le demande, autorisez l’enregistrement de l’écran et l’accès aux fonctions d’accessibilité. Cliquez de nouveau sur le micro pour terminer. Les actions déjà effectuées restent en place.

[Connexion des modèles en anglais](../GUIDE.md#connect-a-vision-model) · [Développement et tests en anglais](../ARCHITECTURE.md#development) · [Licence MIT](../../LICENSE)
