// ============================================================================
// GUESSING API - Azure Container App
// ============================================================================
// Ce module Bicep déploie une Azure Container App pour l'API du jeu de devinette.
// L'application est une API FastAPI qui permet aux utilisateurs de deviner un nombre secret.
//
// Fonctionnalités:
// - Déploiement d'un conteneur avec scaling automatique (0 à N replicas)
// - Configuration de l'ingress (accès HTTP externe)
// - Sondes de santé (liveness et readiness probes)
// - Intégration avec Azure Container Registry via Managed Identity
// ============================================================================

targetScope = 'resourceGroup'

// ------------------
//    PARAMETERS
// ------------------

// ID de l'environnement Container Apps où déployer l'application
// L'environnement fournit le réseau, les logs et l'isolation pour les apps
@description('Container apps environment id where the container app will be deployed')
param containerAppsEnvironmentId string

// Identité managée pour accéder au Container Registry sans mot de passe
// Utilise le rôle AcrPull pour tirer les images de manière sécurisée
@description('Assigned Identity Id for Container Registry, as container apps needs to access images')
param containerRegistryUserAssignedIdentityId string

// URL du serveur de registre (ex: myregistry.azurecr.io)
@description('Container Registry Login Server')
param containerRegistryLoginServer string

// Nom de la Container App (utilisé aussi pour le nom du conteneur)
@description('Container App Name being used for deployment')
param containerAppName string

// Image Docker complète avec tag (ex: myregistry.azurecr.io/app:v1)
@description('Container app image being used for deployment')
param containerAppImage string

// Port sur lequel l'application écoute (FastAPI/Uvicorn utilise 8080)
@description('Container app port being used')
param containerAppPort int = 8080

// Nombre minimum de replicas - 0 permet le scale-to-zero pour économiser les coûts
@description('Minimum number of replicas')
@minValue(0)
@maxValue(10)
param minReplicas int = 0

// Nombre maximum de replicas pour gérer les pics de charge
@description('Maximum number of replicas')
@minValue(1)
@maxValue(30)
param maxReplicas int = 3

// Région Azure pour le déploiement
@description('Location of the resource')
param location string = resourceGroup().location

// Nombre secret optionnel - si vide, l'API génère un nombre aléatoire
@description('Secret number for the game (optional)')
param secretNumber string = ''

// ------------------
//    RESOURCES
// ------------------

// Ressource principale: Azure Container App
// Une Container App est un conteneur serverless managé par Azure
resource containerApp 'Microsoft.App/containerApps@2023-11-02-preview' = {
  name: containerAppName
  location: location
  
  // Configuration de l'identité managée (User-Assigned)
  // Permet à l'app d'accéder au Container Registry sans stocker de credentials
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${containerRegistryUserAssignedIdentityId}': {}
    }
  }
  
  properties: {
    // Lien vers l'environnement Container Apps (réseau, logs, etc.)
    managedEnvironmentId: containerAppsEnvironmentId
    
    // Template: définit les conteneurs et le scaling
    template: {
      containers: [
        {
          name: containerAppName
          image: containerAppImage
          
          // Variables d'environnement pour le conteneur
          // concat() permet d'ajouter conditionnellement SECRET_NUMBER
          env: concat([
            {
              name: 'APP_PORT'
              value: string(containerAppPort)
            }
          ], !empty(secretNumber) ? [
            {
              name: 'SECRET_NUMBER'
              value: secretNumber
            }
          ] : [])
          
          // Ressources allouées au conteneur (CPU et mémoire)
          // 0.25 vCPU et 0.5 Go RAM - configuration minimale économique
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          
          // Sondes de santé pour Kubernetes/Container Apps
          probes: [
            {
              // Liveness Probe: vérifie si l'app est vivante
              // Si échec répété, le conteneur est redémarré
              type: 'Liveness'
              httpGet: {
                path: '/status'
                port: containerAppPort
              }
              initialDelaySeconds: 10  // Attendre 10s avant le premier check
              periodSeconds: 30        // Vérifier toutes les 30s
            }
            {
              // Readiness Probe: vérifie si l'app est prête à recevoir du trafic
              // Si échec, le conteneur est retiré du load balancer
              type: 'Readiness'
              httpGet: {
                path: '/status'
                port: containerAppPort
              }
              initialDelaySeconds: 5   // Attendre 5s avant le premier check
              periodSeconds: 10        // Vérifier toutes les 10s
            }
          ]
        }
      ]
      
      // Configuration du scaling automatique (autoscaling)
      scale: {
        minReplicas: minReplicas  // 0 = scale-to-zero quand pas de trafic
        maxReplicas: maxReplicas  // Limite haute pour contrôler les coûts
        rules: [
          {
            // Règle de scaling basée sur le nombre de requêtes HTTP concurrentes
            // Ajoute un replica tous les 50 requêtes simultanées
            name: 'http-scaling'
            http: {
              metadata: {
                concurrentRequests: '50'
              }
            }
          }
        ]
      }
    }
    
    // Configuration: registre, ingress, révisions
    configuration: {
      // Configuration du Container Registry avec authentification par identité managée
      registries: [ 
        { 
          server: containerRegistryLoginServer
          identity: containerRegistryUserAssignedIdentityId  // Pas de mot de passe!
        } 
      ]
      
      // Mode de révision: 'single' = une seule version active à la fois
      // Alternative: 'multiple' pour le traffic splitting (blue/green, canary)
      activeRevisionsMode: 'single'
      
      // Configuration de l'ingress (entrée HTTP)
      ingress: {
        external: true              // Accessible depuis Internet
        targetPort: containerAppPort // Port du conteneur à exposer
        transport: 'http'           // Protocole HTTP (HTTPS géré par le load balancer)
        allowInsecure: false        // Force HTTPS (redirection automatique)
        
        // Politique CORS pour permettre les appels depuis n'importe quel domaine
        // Important pour les appels depuis un frontend web
        corsPolicy: {
          allowedOrigins: [
            '*'  // Tous les domaines (à restreindre en production!)
          ]
          allowedMethods: [
            'GET'
            'POST'
            'OPTIONS'
          ]
          allowedHeaders: [
            '*'
          ]
        }
      }
    }
  }
}

// ------------------
//    OUTPUTS
// ------------------

// Nom de la Container App créée (utile pour les références dans d'autres modules)
output containerAppName string = containerApp.name

// FQDN (Fully Qualified Domain Name) généré automatiquement par Azure
// Format: <app-name>.<environment-unique-id>.<region>.azurecontainerapps.io
output containerAppFqdn string = containerApp.properties.configuration.ingress.fqdn

// URL complète avec protocole HTTPS pour accéder à l'API
// Exemple: https://guessing-api.happyriver-12345.swedencentral.azurecontainerapps.io
output containerAppUrl string = 'https://${containerApp.properties.configuration.ingress.fqdn}'
