// ============================================================================
// AZURE CONTAINER REGISTRY (ACR) - Registre d'images Docker
// ============================================================================
// Ce module Bicep déploie:
// - Azure Container Registry: stockage privé des images Docker
// - User-Assigned Managed Identity: identité pour l'authentification sans mot de passe
// - Role Assignment: permission AcrPull pour tirer les images
//
// Architecture de sécurité:
// Les Container Apps utilisent une identité managée (pas de credentials stockés)
// pour s'authentifier auprès du registre et télécharger les images.
// ============================================================================

// ------------------
//    PARAMETERS
// ------------------

// Nom du Container Registry (doit être unique globalement dans Azure)
// Caractères alphanumériques uniquement, pas de tirets
@description('Container registry name')
param containerRegistryName string

// Nom de l'identité managée qui sera utilisée pour l'authentification
@description('The name of the user assigned identity to create.')
param containerRegistryUserAssignedIdentityName string

// Région Azure de déploiement
@description('The location of the container registry.')
param location string

// ------------------
//    VARIABLES
// ------------------

// GUID du rôle intégré "AcrPull" dans Azure
// Ce rôle permet de télécharger (pull) des images depuis le registre
// Documentation: https://learn.microsoft.com/azure/container-registry/container-registry-roles
var containerRegistryPullRoleGuid = '7f951dda-4ed3-4680-a7ca-43fe172d538d'

// ------------------
//    RESOURCES
// ------------------

// Azure Container Registry: registre privé pour stocker les images Docker
// Similaire à Docker Hub mais privé et intégré à Azure
resource containerRegistry 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: containerRegistryName
  location: location
  sku: {
    // Basic: tier économique, suffisant pour dev/test
    // Standard/Premium: pour production (géoréplication, webhooks, etc.)
    name: 'Basic'
  }
  properties: {
    // Admin user activé pour permettre le build via az acr build
    // En production, préférer l'authentification par identité managée
    adminUserEnabled: true
  }
}

// User-Assigned Managed Identity: identité Azure AD pour l'authentification
// Contrairement à System-Assigned, cette identité peut être partagée entre ressources
resource containerRegistryUserAssignedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: containerRegistryUserAssignedIdentityName
  location: location
}

// Role Assignment: attribution du rôle AcrPull à l'identité managée
// Cela permet aux Container Apps de télécharger les images sans mot de passe
resource containerRegistryRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  // Nom unique basé sur un GUID déterministe (évite les duplications)
  name: guid(subscription().id, containerRegistryName, containerRegistryUserAssignedIdentityName) 
  // Scope: le rôle s'applique uniquement à ce Container Registry
  scope: containerRegistry
  properties: {
    // Principal ID = identité qui reçoit le rôle
    principalId: containerRegistryUserAssignedIdentity.properties.principalId
    // Rôle AcrPull (lecture seule des images)
    roleDefinitionId: resourceId('Microsoft.Authorization/roleDefinitions', containerRegistryPullRoleGuid)
    // Type de principal: ServicePrincipal pour les identités managées
    principalType: 'ServicePrincipal'
  }
}

// ------------------
//    OUTPUTS
// ------------------

// Nom du registre (ex: crdevsweguessing01)
output containerRegistryName string = containerRegistry.name

// URL du serveur de login (ex: crdevsweguessing01.azurecr.io)
// Utilisé pour tagguer et pousser les images
output containerRegistryLoginServer string = containerRegistry.properties.loginServer

// ID complet de l'identité managée (Resource ID Azure)
// Format: /subscriptions/.../resourceGroups/.../providers/Microsoft.ManagedIdentity/userAssignedIdentities/...
output containerRegistryManagedIdentityId string = containerRegistryUserAssignedIdentity.id

// Client ID de l'identité (utilisé pour l'authentification OAuth)
output containerRegistryManagedIdentityClientId string = containerRegistryUserAssignedIdentity.properties.clientId

// Object ID (Principal ID) de l'identité dans Azure AD
// Utilisé pour les attributions de rôles RBAC
output containerRegistryManagedIdentityObjectId string = containerRegistryUserAssignedIdentity.properties.principalId
