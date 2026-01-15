# Infrastructure Azure - Guessing Game API

Cette infrastructure déploie votre API Guessing Game sur **Azure Container Apps** avec **API Management**.

## 🏗️ Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                            Azure Resource Group                          │
│                                                                          │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                    API Management (Consumption)                   │   │
│  │  ┌─────────────────────────────────────────────────────────┐    │   │
│  │  │  /game/check-guess  →  Rate Limiting  →  Backend        │    │   │
│  │  │  /game/status       →  Subscription    →  Container App │    │   │
│  │  │  /game/reset        →  Analytics       →                │    │   │
│  │  └─────────────────────────────────────────────────────────┘    │   │
│  └───────────────────────────────┬─────────────────────────────────┘   │
│                                  │                                       │
│  ┌───────────────────────────────▼─────────────────────────────────┐   │
│  │              Container Apps Environment (VNet)                   │   │
│  │  ┌─────────────────────────────────────────────────────────┐    │   │
│  │  │                   guessing-api                           │    │   │
│  │  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐     │    │   │
│  │  │  │  Replica 1  │  │  Replica 2  │  │  Replica N  │     │    │   │
│  │  │  │  (FastAPI)  │  │  (FastAPI)  │  │  (FastAPI)  │     │    │   │
│  │  │  └─────────────┘  └─────────────┘  └─────────────┘     │    │   │
│  │  │        Scale: 0-3 replicas (HTTP auto-scaling)          │    │   │
│  │  └─────────────────────────────────────────────────────────┘    │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                                                          │
│  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────────────┐ │
│  │ Container       │  │ Log Analytics   │  │ Application Insights    │ │
│  │ Registry (ACR)  │  │ Workspace       │  │ (Monitoring)            │ │
│  └─────────────────┘  └─────────────────┘  └─────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────┘
```

## 📁 Structure des fichiers

```
infra/
├── main.bicep                     # Infrastructure de base (CAE, ACR)
├── apps.bicep                     # Déploiement des apps + APIM
├── parameters.jsonc               # Paramètres de déploiement
├── naming-rules.json              # Conventions de nommage Azure
├── deploy.sh                      # Script de déploiement automatisé
├── README.md                      # Cette documentation
└── modules/
    ├── infra/
    │   ├── container-apps-env.bicep   # Container Apps Environment
    │   ├── container-registry.bicep   # Azure Container Registry
    │   └── api-management.bicep       # API Management + APIs
    └── apps/
        └── guessing-api.bicep         # Container App de l'API
```

## 🚀 Déploiement

### Prérequis

- Azure CLI installé et connecté (`az login`)
- Docker installé et en cours d'exécution
- Bash shell (Linux/macOS/WSL)
- Droits de création de ressources dans la subscription Azure

### Déploiement rapide

```bash
# Se positionner dans le dossier infra
cd guessing-app/infra

# Rendre le script exécutable
chmod +x deploy.sh

# Lancer le déploiement
./deploy.sh
```

### Configuration personnalisée

Vous pouvez modifier les variables d'environnement avant le déploiement :

```bash
# Configuration personnalisée
export RESOURCE_GROUP="rg-prod-myproject"
export WORKLOAD_NAME="myapi"
export ENVIRONMENT="prod"
export LOCATION="westeurope"
export DEPLOY_APIM="true"
export APIM_PUBLISHER_EMAIL="api-admin@mycompany.com"
export APIM_PUBLISHER_NAME="My Company"

./deploy.sh
```

### Déploiement manuel (étape par étape)

```bash
# 1. Créer le Resource Group
az group create --name rg-dev-guessing --location francecentral

# 2. Déployer l'infrastructure
az deployment group create \
  --resource-group rg-dev-guessing \
  --template-file ./main.bicep \
  --parameters workloadName=guessing environment=dev uniqueId=01

# 3. Build et push de l'image
az acr login --name <ACR_NAME>
docker build -t <ACR_NAME>.azurecr.io/guessing-app/api:v1 ../
docker push <ACR_NAME>.azurecr.io/guessing-app/api:v1

# 4. Déployer l'application
az deployment group create \
  --resource-group rg-dev-guessing \
  --template-file ./apps.bicep \
  --parameters workloadName=guessing environment=dev uniqueId=01 imageTag=v1
```

## 🔧 Paramètres

| Paramètre | Description | Valeur par défaut |
|-----------|-------------|-------------------|
| `workloadName` | Nom du workload (max 10 char) | `guessing` |
| `environment` | Environnement (dev/test/prod) | `dev` |
| `uniqueId` | Identifiant unique | `01` |
| `deployApiManagement` | Déployer APIM | `true` |
| `apimSku` | SKU API Management | `Consumption` |

## 💰 Coûts estimés

| Ressource | SKU | Coût estimé/mois |
|-----------|-----|------------------|
| Container Apps | Consumption | ~$0 (scale to 0) |
| Container Registry | Basic | ~$5 |
| API Management | Consumption | ~$3.50/million calls |
| Log Analytics | Pay-as-you-go | ~$2-5 |

**Total estimé**: ~$10-20/mois pour un usage de développement

## 🔗 Endpoints après déploiement

### Accès direct Container App
- `GET https://<app>.azurecontainerapps.io/status` - Statut du jeu
- `POST https://<app>.azurecontainerapps.io/check-guess` - Soumettre un guess
- `POST https://<app>.azurecontainerapps.io/reset` - Nouveau jeu
- `GET https://<app>.azurecontainerapps.io/docs` - Swagger UI

### Via API Management
- `GET https://<apim>.azure-api.net/game/status`
- `POST https://<apim>.azure-api.net/game/check-guess`
- `POST https://<apim>.azure-api.net/game/reset`

> ⚠️ Les appels via APIM nécessitent une clé d'abonnement (header `Ocp-Apim-Subscription-Key`)

## 📊 Monitoring

Les logs et métriques sont disponibles dans :
- **Application Insights** : Traces, performances, erreurs
- **Log Analytics** : Logs consolidés Container Apps
- **Azure Portal** : Métriques temps réel

```bash
# Voir les logs en temps réel
az containerapp logs show \
  --name guessing-api \
  --resource-group rg-dev-guessing \
  --follow
```

## 🧹 Nettoyage

```bash
# Supprimer toutes les ressources
az group delete --name rg-dev-guessing --yes --no-wait
```
