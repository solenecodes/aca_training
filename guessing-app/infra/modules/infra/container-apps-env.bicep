// ============================================================================
// CONTAINER APPS ENVIRONMENT - Infrastructure de base
// ============================================================================
// Ce module Bicep déploie l'environnement Container Apps et ses dépendances:
// - Log Analytics Workspace: collecte et stockage des logs
// - Application Insights: monitoring et télémétrie des applications
// - Virtual Network: isolation réseau pour les Container Apps
// - Container Apps Environment: plateforme d'exécution des conteneurs
//
// L'environnement Container Apps est similaire à un cluster Kubernetes managé
// mais sans la complexité de gestion de Kubernetes.
// ============================================================================

// ------------------
//    PARAMETERS
// ------------------

// Nom de l'environnement Container Apps
// Cet environnement hébergera toutes les Container Apps du projet
@description('The name of the container apps environment.')
param containerAppsEnvironmentName string

// Nom du workspace Log Analytics pour centraliser tous les logs
// Permet de rechercher et analyser les logs des conteneurs
@description('The name of the Log Analytics workspace.')
param logAnalyticsWorkspaceName string

// Nom de l'instance Application Insights pour le monitoring applicatif
// Fournit des métriques, traces et diagnostics détaillés
@description('The name of the Application Insights instance.')
param appInsightsName string

// Nom du réseau virtuel pour l'isolation réseau
// Les Container Apps seront déployées dans un subnet dédié
@description('The name of the virtual network')
param vnetName string

// Région Azure de déploiement
@description('The location of the container apps environment.')
param location string

// ------------------
//    RESOURCES
// ------------------

// Log Analytics Workspace: stockage centralisé des logs
// Tous les logs des Container Apps seront envoyés ici
// SKU PerGB2018 = facturation basée sur le volume de données ingérées
resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: logAnalyticsWorkspaceName
  location: location
  properties: {
    features: {
      searchVersion: 1  // Version du moteur de recherche Kusto
    }
    sku: {
      name: 'PerGB2018'  // Tarification par Go de données
    }
    retentionInDays: 30  // Conservation des logs pendant 30 jours
  }
}

// Application Insights: monitoring et APM (Application Performance Management)
// Fournit des dashboards, alertes et analyse des performances
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  kind: 'web'  // Type d'application (web, ios, java, etc.)
  properties: {
    Application_Type: 'web'
    // Lien vers Log Analytics pour stocker les données de télémétrie
    WorkspaceResourceId: logAnalyticsWorkspace.id
  }
}

// Virtual Network: réseau virtuel isolé pour les Container Apps
// Permet le contrôle du trafic réseau et l'intégration avec d'autres services Azure
resource vnet 'Microsoft.Network/virtualNetworks@2023-05-01' = {
  name: vnetName
  location: location
  properties: {
    // Espace d'adressage: 10.1.0.0/22 = 1024 adresses IP disponibles
    addressSpace: {
      addressPrefixes: [
        '10.1.0.0/22'
      ]
    }
    subnets: [
      {
        // Subnet dédié à l'infrastructure Container Apps
        name: 'snet-infra'
        properties: {
          // /23 = 512 adresses IP pour les conteneurs
          addressPrefix: '10.1.0.0/23'
          delegations: [
            {
              // Délégation: ce subnet est réservé exclusivement aux Container Apps
              // Azure gère automatiquement les ressources réseau dans ce subnet
              name: 'envdelegation'
              properties: {
                serviceName: 'Microsoft.App/environments'
              }
            }
          ]
        }
      }
    ]
  }
}

// Container Apps Environment: plateforme d'hébergement des conteneurs
// C'est l'équivalent d'un cluster Kubernetes, mais entièrement managé
resource containerAppsEnvironment 'Microsoft.App/managedEnvironments@2023-11-02-preview' = {
  name: containerAppsEnvironmentName
  location: location
  properties: {
    // Configuration des logs: envoi vers Log Analytics
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalyticsWorkspace.properties.customerId
        // Clé partagée pour l'authentification (récupérée dynamiquement)
        sharedKey: logAnalyticsWorkspace.listKeys().primarySharedKey
      }
    }
    // Configuration réseau: intégration avec le VNet
    vnetConfiguration: {
      internal: false  // false = accessible depuis Internet (via ingress)
      infrastructureSubnetId: vnet.properties.subnets[0].id
    }
    // Profils de charge: Consumption = serverless, paiement à l'usage
    // Alternative: Dedicated pour des charges prévisibles
    workloadProfiles: [
      {
        workloadProfileType: 'Consumption'
        name: 'Consumption'
      }
    ]
    // Pas de redondance de zone (économie de coûts pour dev/test)
    // Activer en production pour la haute disponibilité
    zoneRedundant: false
  }
}

// ------------------
//    OUTPUTS
// ------------------

// ID de l'environnement (utilisé par les Container Apps pour s'y rattacher)
output id string = containerAppsEnvironment.id

// Nom de l'environnement
output name string = containerAppsEnvironmentName

// Domaine par défaut généré par Azure
// Format: <unique-id>.<region>.azurecontainerapps.io
// Les apps auront des URLs comme: <app-name>.<domain>
output domain string = containerAppsEnvironment.properties.defaultDomain

// Clé d'instrumentation Application Insights
// Utilisée par les apps pour envoyer de la télémétrie
output appInsightsInstrumentationKey string = appInsights.properties.InstrumentationKey

// Chaîne de connexion Application Insights (méthode recommandée)
output appInsightsConnectionString string = appInsights.properties.ConnectionString
