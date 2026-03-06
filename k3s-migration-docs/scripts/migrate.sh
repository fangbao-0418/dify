#!/bin/bash

# Dify 迁移到 K3s 脚本

set -e

echo "=== Dify 迁移到 K3s 脚本 ==="

# 检查 kubectl 是否可用
if ! command -v kubectl &> /dev/null; then
    echo "错误：kubectl 命令不可用，请安装并配置 kubectl"
    exit 1
fi

# 检查 K3s 集群连接
if ! kubectl cluster-info &> /dev/null; then
    echo "错误：无法连接到 K3s 集群，请检查集群配置"
    exit 1
fi

# 创建命名空间
echo "1. 创建命名空间..."
kubectl apply -f k3s-deployment/namespace.yaml

# 创建配置文件
echo "2. 创建配置文件..."
kubectl apply -f k3s-deployment/configmap.yaml
kubectl apply -f k3s-deployment/secret.yaml

# 创建持久卷声明
echo "3. 创建持久卷声明..."
kubectl apply -f k3s-deployment/pvc.yaml

# 部署数据服务
echo "4. 部署数据服务..."
kubectl apply -f k3s-deployment/deployment-postgres.yaml
echo "   等待 PostgreSQL 服务就绪..."
kubectl wait --for=condition=ready pod -l app=postgres -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-redis.yaml
echo "   等待 Redis 服务就绪..."
kubectl wait --for=condition=ready pod -l app=redis -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-weaviate.yaml
echo "   等待 Weaviate 服务就绪..."
kubectl wait --for=condition=ready pod -l app=weaviate -n dify --timeout=600s

# 部署核心服务
echo "5. 部署核心服务..."
kubectl apply -f k3s-deployment/deployment-api.yaml
echo "   等待 API 服务就绪..."
kubectl wait --for=condition=ready pod -l app=api -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-worker.yaml
echo "   等待 Worker 服务就绪..."
kubectl wait --for=condition=ready pod -l app=worker -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-worker-beat.yaml
echo "   等待 Worker Beat 服务就绪..."
kubectl wait --for=condition=ready pod -l app=worker-beat -n dify --timeout=300s

# 部署辅助服务
echo "6. 部署辅助服务..."
kubectl apply -f k3s-deployment/deployment-web.yaml
echo "   等待 Web 服务就绪..."
kubectl wait --for=condition=ready pod -l app=web -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-plugin-daemon.yaml
echo "   等待 Plugin Daemon 服务就绪..."
kubectl wait --for=condition=ready pod -l app=plugin-daemon -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-sandbox.yaml
echo "   等待 Sandbox 服务就绪..."
kubectl wait --for=condition=ready pod -l app=sandbox -n dify --timeout=300s

kubectl apply -f k3s-deployment/deployment-ssrf-proxy.yaml
echo "   等待 SSRF Proxy 服务就绪..."
kubectl wait --for=condition=ready pod -l app=ssrf-proxy -n dify --timeout=300s

# 部署 Ingress
echo "7. 部署 Ingress..."
kubectl apply -f k3s-deployment/ingress.yaml

# 验证服务状态
echo "8. 验证服务状态..."
echo "   检查所有 Pod 是否正常运行..."
kubectl get pods -n dify

echo "   检查服务是否正常..."
kubectl get services -n dify

echo "   检查 Ingress 是否正常..."
kubectl get ingress -n dify

echo "=== 迁移完成 ==="
echo "请按照迁移指南进行数据迁移和流量切换"
