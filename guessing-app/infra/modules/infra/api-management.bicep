// ============================================================================
// AZURE API MANAGEMENT (APIM) - Passerelle API
// ============================================================================
// Ce module Bicep déploie Azure API Management pour exposer et sécuriser l'API:
// - API Management Service: passerelle et portail développeur
// - Backend: configuration du backend Container App
// - API: définition de l'API avec ses opérations
// - Policies: rate limiting, transformation, routage
// - Product: regroupement d'APIs pour la souscription
//
// Avantages d'API Management:
// - Sécurité: authentification, rate limiting, IP filtering
// - Monitoring: analytics, logging, diagnostics
// - Developer Experience: portail développeur, documentation auto
// - Transformation: modification des requêtes/réponses à la volée
// ============================================================================

// ------------------
//    PARAMETERS
// ------------------

// Nom du service API Management (doit être unique globalement)
@description('The name of the API Management service.')
param apiManagementName string

// Région Azure de déploiement
@description('The location of the API Management service.')
param location string

// Email de l'éditeur (affiché sur le portail développeur)
@description('The email address of the publisher.')
param publisherEmail string

// Nom de l'organisation éditrice
@description('The name of the publisher.')
param publisherName string

// SKU (niveau de service) d'API Management
// - Consumption: serverless, paiement par appel (le moins cher)
// - Developer: pour dev/test avec portail développeur
// - Basic/Standard/Premium: pour production avec SLA
@description('The SKU of the API Management service.')
@allowed([
  'Consumption'
  'Developer'
  'Basic'
  'Standard'
  'Premium'
])
param skuName string = 'Consumption'

// URL du backend (Container App) vers lequel rediriger les requêtes
@description('The backend URL of the Container App API.')
param backendUrl string

// Clé Application Insights pour le logging des requêtes (optionnel)
@description('Application Insights Instrumentation Key for logging.')
param appInsightsInstrumentationKey string = ''

// ------------------
//    RESOURCES
// ------------------

// Service API Management: la passerelle API principale
// Note: le tier Consumption peut prendre 30-45 min à provisionner
resource apiManagement 'Microsoft.ApiManagement/service@2023-05-01-preview' = {
  name: apiManagementName
  location: location
  sku: {
    name: skuName
    // Consumption = 0 (serverless), autres tiers = au moins 1 unité
    capacity: skuName == 'Consumption' ? 0 : 1
  }
  properties: {
    publisherEmail: publisherEmail  // Contact affiché sur le portail
    publisherName: publisherName    // Nom de l'organisation
  }
}

// Logger Application Insights: enregistre toutes les requêtes API
// Conditionnel: déployé uniquement si la clé App Insights est fournie
resource appInsightsLogger 'Microsoft.ApiManagement/service/loggers@2023-05-01-preview' = if (!empty(appInsightsInstrumentationKey)) {
  name: 'appinsights-logger'
  parent: apiManagement
  properties: {
    loggerType: 'applicationInsights'
    credentials: {
      instrumentationKey: appInsightsInstrumentationKey
    }
    isBuffered: true  // Buffer les logs pour de meilleures performances
  }
}

// Backend: configuration du serveur cible (Container App)
// APIM agit comme proxy et redirige les requêtes vers ce backend
resource backend 'Microsoft.ApiManagement/service/backends@2023-05-01-preview' = {
  name: 'guessing-game-backend'
  parent: apiManagement
  properties: {
    url: backendUrl              // URL de la Container App
    protocol: 'http'             // Protocole vers le backend
    description: 'Guessing Game API Backend (Azure Container Apps)'
    tls: {
      // Validation du certificat TLS du backend
      validateCertificateChain: true
      validateCertificateName: true
    }
  }
}

// API: définition de l'API exposée aux clients
// Regroupe les opérations et configure l'accès
resource guessingGameApi 'Microsoft.ApiManagement/service/apis@2023-05-01-preview' = {
  name: 'guessing-game-api'
  parent: apiManagement
  properties: {
    displayName: 'Guessing Game API'
    description: 'API for the Guessing Game application'
    subscriptionRequired: true   // Clé d'abonnement obligatoire
    path: 'game'                 // Préfixe URL: /game/*
    protocols: [
      'https'                    // HTTPS uniquement (sécurisé)
    ]
    serviceUrl: backendUrl       // URL du backend
    apiType: 'http'              // Type REST/HTTP
  }
}

// ============================================================================
// OPÉRATIONS API - Endpoints exposés aux clients
// ============================================================================
// Chaque opération correspond à un endpoint de l'API FastAPI
// Ces définitions génèrent automatiquement la documentation Swagger

// Opération POST /check-guess: vérifier une proposition
// Le joueur soumet un nombre et reçoit un indice (trop haut/bas/correct)
resource checkGuessOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  name: 'check-guess'
  parent: guessingGameApi
  properties: {
    displayName: 'Check Guess'
    method: 'POST'
    urlTemplate: '/check-guess'
    description: 'Submit a guess and check if it matches the secret number'
    // Définition du corps de la requête pour la documentation
    request: {
      representations: [
        {
          contentType: 'application/json'
          examples: {
            default: {
              value: {
                guess: 50  // Exemple: deviner le nombre 50
              }
            }
          }
        }
      ]
    }
    responses: [
      {
        statusCode: 200
        description: 'Guess result'  // Réponse: correct, too_high, too_low
      }
    ]
  }
}

// Opération GET /status: obtenir l'état actuel du jeu
// Retourne le nombre de tentatives et la plage de nombres
resource getStatusOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  name: 'get-status'
  parent: guessingGameApi
  properties: {
    displayName: 'Get Game Status'
    method: 'GET'
    urlTemplate: '/status'
    description: 'Get the current game status'
    responses: [
      {
        statusCode: 200
        description: 'Current game status'
      }
    ]
  }
}

// Opération POST /reset: démarrer une nouvelle partie
// Réinitialise le nombre secret et le compteur de tentatives
resource resetGameOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  name: 'reset-game'
  parent: guessingGameApi
  properties: {
    displayName: 'Reset Game'
    method: 'POST'
    urlTemplate: '/reset'
    description: 'Start a new game'
    responses: [
      {
        statusCode: 200
        description: 'New game started'
      }
    ]
  }
}

// ============================================================================
// POLICIES - Règles de traitement des requêtes
// ============================================================================
// Les policies APIM permettent de transformer et contrôler le trafic API
// Format XML avec 4 sections: inbound, backend, outbound, on-error

resource apiPolicy 'Microsoft.ApiManagement/service/apis/policies@2023-05-01-preview' = {
  name: 'policy'
  parent: guessingGameApi
  properties: {
    value: '''
      <policies>
        <inbound>
          <!-- Hérite des policies parentes -->
          <base />
          <!-- Redirige vers le backend Container App -->
          <set-backend-service backend-id="guessing-game-backend" />
          <!-- Rate limiting: max 100 appels par minute par abonnement -->
          <!-- Protège contre les abus et surcharges -->
          <rate-limit calls="100" renewal-period="60" />
        </inbound>
        <backend>
          <!-- Traitement avant l'envoi au backend -->
          <base />
        </backend>
        <outbound>
          <!-- Traitement de la réponse avant envoi au client -->
          <base />
        </outbound>
        <on-error>
          <!-- Gestion des erreurs -->
          <base />
        </on-error>
      </policies>
    '''
    format: 'xml'
  }
  // S'assurer que le backend existe avant de créer la policy
  dependsOn: [
    backend
  ]
}

// ============================================================================
// PRODUCT - Regroupement d'APIs pour la souscription
// ============================================================================
// Un Product est un "package" d'APIs qu'on peut exposer aux développeurs
// Les développeurs souscrivent à un Product pour obtenir une clé d'API

resource product 'Microsoft.ApiManagement/service/products@2023-05-01-preview' = {
  name: 'guessing-game-product'
  parent: apiManagement
  properties: {
    displayName: 'Guessing Game'
    description: 'Access to the Guessing Game API'
    subscriptionRequired: true   // Clé d'abonnement obligatoire
    approvalRequired: false      // Auto-approbation (pas de validation manuelle)
    state: 'published'           // Visible et accessible
  }
}

// Association API -> Product
// Permet aux abonnés du Product d'accéder à cette API
resource productApi 'Microsoft.ApiManagement/service/products/apis@2023-05-01-preview' = {
  name: guessingGameApi.name
  parent: product
}

// ------------------
//    OUTPUTS
// ------------------

// Nom du service API Management
output apiManagementName string = apiManagement.name

// URL de la passerelle API (point d'entrée pour les clients)
// Format: https://<name>.azure-api.net
// Les APIs sont accessibles via: <gatewayUrl>/<api-path>/*
output apiManagementGatewayUrl string = apiManagement.properties.gatewayUrl

// URL du portail développeur (documentation et gestion des clés)
// Note: le tier Consumption n'a pas de portail développeur
// L'opérateur ?? fournit une valeur de fallback si null
output apiManagementPortalUrl string = apiManagement.properties.developerPortalUrl ?? 'Not available (Consumption tier)'
