// ============================================================================
// MAIN.BICEP - Déploiement de l'infrastructure de base
// ============================================================================
// Ce fichier Bicep est la PREMIÈRE ÉTAPE du déploiement.
// Il crée l'infrastructure nécessaire pour héberger les applications:
// - Container Apps Environment: plateforme d'exécution des conteneurs
// - Container Registry (ACR): stockage des images Docker
// - Virtual Network: isolation réseau
// - Log Analytics + App Insights: monitoring et logs
//
// Ordre de déploiement:
// 1. main.bicep    → Infrastructure (ce fichier) ← VOUS ÊTES ICI
// 2. apps.bicep    → Applications (Container Apps, API Management)
//
// Exécution via deploy.sh:
//   az deployment group create --template-file ./main.bicep --parameters ...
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

// Région Azure de déploiement
// Par défaut: même région que le Resource Group
@description('The location for all resources.')
param location string = resourceGroup().location

// ============================================================================
// PARAMÈTRES API MANAGEMENT (utilisés dans apps.bicep, définis ici pour cohérence)
// ============================================================================
// Note: Ces paramètres sont présents ici mais utilisés principalement par apps.bicep
// Ils permettent de passer les valeurs via deploy.sh de manière cohérente

@description('Deploy API Management (set to false for cost savings during development).')
param deployApiManagement bool = true

@description('Publisher email for API Management.')
param apimPublisherEmail string = 'admin@contoso.com'

@description('Publisher name for API Management.')
param apimPublisherName string = 'Contoso'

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
// Ce fichier contient:
// - regionAbbreviations: swedencentral → "swc", westeurope → "weu", etc.
// - resourceTypeAbbreviations: containerAppsEnvironment → "cae", containerRegistry → "cr", etc.
var naming = json(loadTextContent('./naming-rules.json'))

// Suffixe commun pour tous les noms de ressources
// Format: <env>-<region>-<workload>-<uniqueId>
// Exemple: dev-swc-guessing-01
// Ce format assure:
// - Unicité des noms (grâce au uniqueId)
// - Identification facile (environnement et région visibles)
// - Cohérence entre toutes les ressources du projet
var resourceSuffix = format(
  '{0}-{1}-{2}-{3}',
  environment,
  naming.regionAbbreviations[location],
  workloadName,
  uniqueId
)

// ------------------
// INFRASTRUCTURE
// ------------------
// Ces modules créent l'infrastructure de base
// Ils sont déployés en parallèle car ils n'ont pas de dépendances entre eux

// Module 1: Container Apps Environment + Monitoring
// Crée: VNet, Log Analytics, App Insights, Container Apps Environment
// C'est la "maison" où vivront nos Container Apps
module containerAppsEnvironment 'modules/infra/container-apps-env.bicep' = {
  // Nom du déploiement (visible dans l'historique Azure Portal)
  name: '${deployment().name}-infra-cae'
  params: {
    location: location
    // Noms des ressources générés selon les conventions de nommage
    // Exemples pour dev-swc-guessing-01:
    // - appi-dev-swc-guessing-01 (Application Insights)
    // - cae-dev-swc-guessing-01  (Container Apps Environment)
    // - log-dev-swc-guessing-01  (Log Analytics Workspace)
    // - vnet-dev-swc-guessing-01 (Virtual Network)
    appInsightsName: '${naming.resourceTypeAbbreviations.applicationInsights}-${resourceSuffix}'
    containerAppsEnvironmentName: '${naming.resourceTypeAbbreviations.containerAppsEnvironment}-${resourceSuffix}'
    logAnalyticsWorkspaceName: '${naming.resourceTypeAbbreviations.logAnalyticsWorkspace}-${resourceSuffix}'
    vnetName: '${naming.resourceTypeAbbreviations.virtualNetwork}-${resourceSuffix}'
  }
}

// Module 2: Container Registry + Managed Identity
// Crée: ACR (stockage des images Docker), Managed Identity (authentification sans mot de passe)
// Le registre stockera les images construites par deploy.sh
module containerRegistry 'modules/infra/container-registry.bicep' = {
  name: '${deployment().name}-infra-acr'
  params: {
    location: location
    // Nom du registre SANS tirets (contrainte Azure: alphanumériques uniquement)
    // Exemple: crdevswcguessing01
    containerRegistryName: replace('${naming.resourceTypeAbbreviations.containerRegistry}${resourceSuffix}', '-', '')
    // Nom de l'identité managée pour l'accès au registre
    // Exemple: id-cr-dev-swc-guessing-01
    containerRegistryUserAssignedIdentityName: '${naming.resourceTypeAbbreviations.managedIdentity}-${naming.resourceTypeAbbreviations.containerRegistry}-${resourceSuffix}'
  }
}

// ------------------
// OUTPUTS (Infrastructure)
// ------------------
// Ces valeurs sont retournées après le déploiement et utilisées par:
// 1. deploy.sh: pour afficher les informations et construire/pousser les images
// 2. apps.bicep: pour référencer les ressources créées ici

// Container Apps Environment
output containerAppsEnvironmentId string = containerAppsEnvironment.outputs.id
output containerAppsEnvironmentName string = containerAppsEnvironment.outputs.name
// Domaine généré par Azure (ex: happyriver-12345.swedencentral.azurecontainerapps.io)
output containerAppsEnvironmentDomain string = containerAppsEnvironment.outputs.domain

// Container Registry
output containerRegistryName string = containerRegistry.outputs.containerRegistryName
// URL du serveur (ex: crdevswcguessing01.azurecr.io) - utilisé pour docker push/pull
output containerRegistryLoginServer string = containerRegistry.outputs.containerRegistryLoginServer
// ID de l'identité managée - utilisé par les Container Apps pour s'authentifier
output containerRegistryManagedIdentityId string = containerRegistry.outputs.containerRegistryManagedIdentityId

// Application Insights - clé pour le monitoring (optionnel, peut être passé à APIM)
output appInsightsInstrumentationKey string = containerAppsEnvironment.outputs.appInsightsInstrumentationKey
