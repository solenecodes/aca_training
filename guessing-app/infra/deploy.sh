#!/usr/bin/env bash
set -e

# ==================================
# 📝 CONFIGURATION - Modifie ces valeurs ici
# ==================================

# Groupe de ressources
RESOURCE_GROUP="rg-solenemorais-6502"
CREATE_RESOURCE_GROUP="false"              # "false" pour utiliser un RG existant

# Paramètres du déploiement
WORKLOAD_NAME="guessing"
ENVIRONMENT="dev"
UNIQUE_ID="01"
LOCATION="swedencentral"

# API Management (optionnel)
DEPLOY_APIM="true"                        # "false" pour ne pas déployer APIM
APIM_PUBLISHER_EMAIL="solenemorais@MngEnvMCAP708832.onmicrosoft.com"
APIM_PUBLISHER_NAME="Solene Morais"
APIM_SKU="Consumption"                    # "Consumption" ou "Developer"

# ==================================
# 🚀 Début du déploiement (ne pas modifier ci-dessous)
# ==================================

echo "========================================"
echo "  Guessing Game - Azure Deployment"
echo "========================================"
echo "Resource Group: $RESOURCE_GROUP"
echo "Workload Name: $WORKLOAD_NAME"
echo "Environment: $ENVIRONMENT"
echo "Location: $LOCATION"
echo "Deploy API Management: $DEPLOY_APIM"
echo "========================================"

# ----------------------------------
# Step 1: Create Resource Group (optional)
# ----------------------------------
if [ "$CREATE_RESOURCE_GROUP" = "true" ]; then
  echo ""
  echo "📁 Creating Resource Group..."
  az group create \
    --name $RESOURCE_GROUP \
    --location $LOCATION \
    --output none
  echo "✅ Resource Group created: $RESOURCE_GROUP"
else
  echo ""
  echo "📁 Using existing Resource Group: $RESOURCE_GROUP"
fi

# ----------------------------------
# Step 2: Deploy Infrastructure
# ----------------------------------
echo ""
echo "🏗️  Deploying Infrastructure (Container Apps Environment, ACR)..."
AZ_INFRA_DEPLOYMENT=$(az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file ./main.bicep \
  --parameters workloadName=$WORKLOAD_NAME \
  --parameters environment=$ENVIRONMENT \
  --parameters uniqueId=$UNIQUE_ID \
  --query 'properties.outputs' \
  --output json)

echo "✅ Infrastructure deployed!"

# Extract outputs
REGISTRY_NAME=$(echo $AZ_INFRA_DEPLOYMENT | jq -r '.containerRegistryName.value')
REGISTRY_SERVER=$(echo $AZ_INFRA_DEPLOYMENT | jq -r '.containerRegistryLoginServer.value')

echo "   Container Registry: $REGISTRY_SERVER"

# ----------------------------------
# Step 3: Build & Push Container Image (in Azure - no local Docker needed)
# ----------------------------------
echo ""
echo "🐳 Building image in Azure Container Registry..."
export TIMESTAMP=$(date +%s)
IMAGE_NAME="guessing-app/api:${TIMESTAMP}"

az acr build \
  --registry $REGISTRY_NAME \
  --image $IMAGE_NAME \
  --file ../Dockerfile \
  ../

echo "✅ Image built: ${REGISTRY_SERVER}/${IMAGE_NAME}"

# ----------------------------------
# Step 4: Deploy Container Apps + API Management
# ----------------------------------
echo ""
echo "🚀 Deploying Container App and API Management..."
AZ_APPS_DEPLOYMENT=$(az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file ./apps.bicep \
  --parameters workloadName=$WORKLOAD_NAME \
  --parameters environment=$ENVIRONMENT \
  --parameters uniqueId=$UNIQUE_ID \
  --parameters imageTag=$TIMESTAMP \
  --parameters deployApiManagement=$DEPLOY_APIM \
  --parameters apimPublisherEmail=$APIM_PUBLISHER_EMAIL \
  --parameters apimPublisherName="$APIM_PUBLISHER_NAME" \
  --parameters apimSku=$APIM_SKU \
  --query 'properties.outputs' \
  --output json)

echo "✅ Application deployed!"

# ----------------------------------
# Step 5: Display Results
# ----------------------------------
echo ""
echo "========================================"
echo "  🎉 Deployment Complete!"
echo "========================================"

CONTAINER_APP_URL=$(echo $AZ_APPS_DEPLOYMENT | jq -r '.containerAppUrl.value')
APIM_GATEWAY_URL=$(echo $AZ_APPS_DEPLOYMENT | jq -r '.apiManagementGatewayUrl.value')
APIM_PORTAL_URL=$(echo $AZ_APPS_DEPLOYMENT | jq -r '.apiManagementPortalUrl.value')

echo ""
echo "📱 Container App URL (Direct):"
echo "   $CONTAINER_APP_URL"
echo ""
echo "   Test endpoints:"
echo "   - GET  $CONTAINER_APP_URL/status"
echo "   - POST $CONTAINER_APP_URL/check-guess"
echo "   - POST $CONTAINER_APP_URL/reset"
echo "   - GET  $CONTAINER_APP_URL/docs (Swagger UI)"

if [ "$DEPLOY_APIM" = "true" ]; then
  echo ""²
  echo "🌐 API Management Gateway:"
  echo "   $APIM_GATEWAY_URL/game"
  echo ""
  echo "📚 Developer Portal:"
  echo "   $APIM_PORTAL_URL"
  echo ""
  echo "   Note: API Management (Consumption tier) may take 30-45 min to provision."
fi

echo ""
echo "========================================"
