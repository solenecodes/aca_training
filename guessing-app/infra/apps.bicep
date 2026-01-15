// ============================================================================
// APPS.BICEP - Déploiement des applications
// ============================================================================
// Ce fichier Bicep est la DEUXIÈME ÉTAPE du déploiement (après main.bicep).
// Il déploie les applications sur l'infrastructure existante:
// - Container App: l'API du jeu de devinette (guessing-api)
// - API Management: passerelle API optionnelle pour sécuriser l'accès
//
// Ordre de déploiement:
// 1. main.bicep    → Infrastructure (Container Apps Environment, ACR, VNet, etc.)
// 2. apps.bicep    → Applications (Container Apps, API Management) ← CE FICHIER
//
// Ce fichier référence des ressources EXISTANTES créées par main.bicep
// via le mot-clé "existing" (pas de création, juste une référence).
// ============================================================================

targetScope = 'resourceGroup'

// ------------------
//    PARAMETERS
// ------------------

// Nom du workload (projet) - utilisé pour générer les noms de ressources
// Exemple: "guessing" → les ressources contiendront "guessing" dans leur nom
@minLength(2)
@maxLength(10)
@description('The name of the workload that is being deployed. Up to 10 characters long.')
param workloadName string

// Environnement de déploiement (dev, test, prod, etc.)
// Utilisé pour différencier les ressources par environnement
@minLength(2)
@maxLength(8)
@description('The name of the environment (e.g. "dev", "test", "prod", "uat", "dr", "qa"). Up to 8 characters long.')
param environment string

// Identifiant unique pour éviter les collisions de noms
// Exemple: "01" → permet d'avoir plusieurs déploiements dans le même environnement
@minLength(1)
@description('Unique identifier to ensure resource name uniqueness.')
param uniqueId string

// Tag de l'image Docker à déployer
// Correspond au timestamp généré lors du build (ex: "1705234567")
// Permet de déployer une version spécifique de l'application
@description('The tag/version to use for the container image.')
param imageTag string

// Région Azure de déploiement
@description('The location for all resources.')
param location string = resourceGroup().location

// Flag pour activer/désactiver API Management
// false = économie de coûts pendant le développement (APIM peut coûter cher)
@description('Deploy API Management (set to false for cost savings during development).')
param deployApiManagement bool = true

// Configuration d'API Management
@description('Publisher email for API Management.')
param apimPublisherEmail string = 'admin@contoso.com'

@description('Publisher name for API Management.')
param apimPublisherName string = 'Contoso'

// SKU d'API Management
// - Consumption: serverless, le moins cher (~gratuit pour faible usage)
// - Developer: pour dev/test, inclut le portail développeur
@description('API Management SKU (Consumption is cheapest).')
@allowed([
  'Consumption'
  'Developer'
])
param apimSku string = 'Consumption'

// ------------------
// VARIABLES
// ------------------

// Chargement des règles de nommage depuis un fichier JSON externe
// Contient les abréviations pour les types de ressources et les régions
// Exemple: containerAppsEnvironment → "cae", swedencentral → "swc"
var naming = json(loadTextContent('./naming-rules.json'))

// Suffixe commun pour tous les noms de ressources
// Format: <env>-<region>-<workload>-<uniqueId>
// Exemple: dev-swc-guessing-01
var resourceSuffix = format(
  '{0}-{1}-{2}-{3}',
  environment,
  naming.regionAbbreviations[location],
  workloadName,
  uniqueId
)

// ------------------
// EXISTING RESOURCES
// ------------------
// Ces ressources ont été créées par main.bicep lors de la première étape
// Le mot-clé "existing" permet de les référencer sans les recréer
// Bicep vérifie que ces ressources existent au moment du déploiement

// Environnement Container Apps (créé par main.bicep)
// Fournit le réseau, les logs et l'isolation pour nos Container Apps
resource containerAppsEnvironment 'Microsoft.App/managedEnvironments@2023-11-02-preview' existing = {
  name: '${naming.resourceTypeAbbreviations.containerAppsEnvironment}-${resourceSuffix}'
}

// Container Registry (créé par main.bicep)
// Stocke nos images Docker - on a besoin de son URL pour télécharger les images
resource containerRegistry 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: replace('${naming.resourceTypeAbbreviations.containerRegistry}${resourceSuffix}', '-', '')
}

// Identité managée pour l'accès au Container Registry (créée par main.bicep)
// Permet aux Container Apps de télécharger les images sans mot de passe
resource containerRegistryUserAssignedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' existing = {
  name: '${naming.resourceTypeAbbreviations.managedIdentity}-${naming.resourceTypeAbbreviations.containerRegistry}-${resourceSuffix}'
}

// ------------------
// CONTAINER APPS
// ------------------
// Déploiement de l'API du jeu de devinette
// Cette Container App exécute l'image Docker construite à partir de notre code Python

module guessingApi 'modules/apps/guessing-api.bicep' = {
  // Nom du déploiement (visible dans l'historique des déploiements Azure)
  name: '${deployment().name}-guessing-api'
  params: {
    location: location
    // ID de l'environnement où déployer l'app
    containerAppsEnvironmentId: containerAppsEnvironment.id
    // Identité managée pour l'authentification au registre
    containerRegistryUserAssignedIdentityId: containerRegistryUserAssignedIdentity.id
    // URL du serveur de registre (ex: crdevswcguessing01.azurecr.io)
    containerRegistryLoginServer: containerRegistry.properties.loginServer
    // Nom de la Container App
    containerAppName: 'guessing-api'
    // Image complète: <registry>/<repo>:<tag>
    // Exemple: crdevswcguessing01.azurecr.io/guessing-app/api:1705234567
    containerAppImage: '${containerRegistry.properties.loginServer}/guessing-app/api:${imageTag}'
    // Port sur lequel l'application FastAPI écoute
    containerAppPort: 8080
    // Scaling: 0 replica quand pas de trafic (économie de coûts)
    minReplicas: 0
    // Maximum 3 replicas pour gérer les pics de charge
    maxReplicas: 3
  }
}

// ------------------
// API MANAGEMENT (Optional)
// ------------------
// Passerelle API pour sécuriser et exposer l'API
// Conditionnel: déployé uniquement si deployApiManagement = true
// Note: le tier Consumption peut prendre 30-45 minutes à provisionner

module apiManagement 'modules/infra/api-management.bicep' = if (deployApiManagement) {
  name: '${deployment().name}-apim'
  params: {
    location: location
    // Nom unique de l'instance APIM
    apiManagementName: '${naming.resourceTypeAbbreviations.apiManagement}-${resourceSuffix}'
    // Informations de l'éditeur (affichées sur le portail)
    publisherEmail: apimPublisherEmail
    publisherName: apimPublisherName
    skuName: apimSku
    // URL du backend = URL de la Container App
    // APIM redirigera les requêtes vers cette URL
    backendUrl: guessingApi.outputs.containerAppUrl
  }
  // S'assurer que la Container App est créée avant APIM
  // Car APIM a besoin de l'URL de la Container App
  dependsOn: [
    guessingApi
  ]
}

// ------------------
// OUTPUTS
// ------------------
// Valeurs exposées après le déploiement
// Utilisées par deploy.sh pour afficher les URLs à l'utilisateur

// Nom de la Container App déployée
output containerAppName string = guessingApi.outputs.containerAppName

// URL directe de la Container App (accès sans passer par APIM)
// Exemple: https://guessing-api.happyriver-12345.swedencentral.azurecontainerapps.io
output containerAppUrl string = guessingApi.outputs.containerAppUrl

// URL de la passerelle APIM (si déployée)
// Exemple: https://apim-dev-swc-guessing-01.azure-api.net
// Les APIs sont accessibles via: <gatewayUrl>/game/*
output apiManagementGatewayUrl string = deployApiManagement ? apiManagement.outputs.apiManagementGatewayUrl : 'Not deployed'

// URL du portail développeur APIM (si déployé)
// Permet aux développeurs de découvrir l'API et obtenir des clés
output apiManagementPortalUrl string = deployApiManagement ? apiManagement.outputs.apiManagementPortalUrl : 'Not deployed'
