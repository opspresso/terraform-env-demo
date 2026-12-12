# eks
# https://github.com/terraform-aws-modules/terraform-aws-eks

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.29.0"

  name = var.name

  kubernetes_version = var.kubernetes_version

  vpc_id     = local.vpc_id
  subnet_ids = local.private_subnets

  ip_family = var.ip_family
  # Alloy·Forge NetworkPolicy가 DNS(172.20.0.10)·API(172.20.0.1) Service IP를 고정값으로 사용합니다.
  service_ipv4_cidr          = "172.20.0.0/16"
  create_cni_ipv6_iam_policy = var.ip_family == "ipv6" ? true : false

  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  enable_cluster_creator_admin_permissions = true

  # EKS Auto Mode with custom NodePools only (6-eks-node, 7-eks-shared). No built-in pool is enabled:
  # the built-in pools cannot be edited and `system` allows arm64 Graviton5 (generation 9).
  # On those nodes the network policy agent gets ENOMEM on BPF map writes and never applies
  # the Pod's policy. No Pod needs the system pool: the EFS CSI controller tolerates its taint but runs elsewhere.
  # The module still creates the Auto Mode node role; the custom NodeClasses use it, and
  # 05-auto-node-access.tf keeps its EC2 access entry.
  create_auto_mode_iam_resources = true
  compute_config = {
    enabled = true
  }

  access_entries = local.access_entries

  # Cost first: the api and audit control plane logs cost about $80 a month in CloudWatch ingestion.
  # Only the authenticator log (sign-in failures) is kept, for 30 days.
  enabled_log_types                      = ["authenticator"]
  cloudwatch_log_group_retention_in_days = 30

  addons = {
    # Auto Mode에는 EBS 드라이버만 내장되어 있습니다. EFS는 정적 PV로만 쓰므로 컨트롤러에 AWS 권한을 주지 않습니다.
    aws-efs-csi-driver = {
      addon_version               = "v3.5.3-eksbuild.1"
      resolve_conflicts_on_create = "OVERWRITE"
      # The node DaemonSet's RBAC may patch every Node, taints and labels included; a kubelet may not change its own
      # taints. Admission policy efs-csi-node-own-node (argocd-env-addons charts/cluster-admission-policies) limits the
      # token to removing efs.csi.aws.com/agent-not-ready from the Node its Pod runs on, and denies every other change.
      # It still must not run where code can gain node root or runs untrusted: gha-runners (privileged ARC runners),
      # ci-docker (privileged dind of agent* CI) and the Agent Forge Sandbox pools (taint agent-forge/workspace:
      # workspaces, ci-sandboxes). None of them mounts EFS. This configuration sets no node.nodeSelector, so the DaemonSet tolerates
      # only the exact taints listed here (key, value and effect) instead of every taint; a new tainted NodePool gets
      # no EFS node until its taint is added.
      configuration_values = jsonencode({
        node = {
          tolerations = [
            for taint in [
              ["opspresso.com/tier", "core"],                # core-2c
              ["agentops.clush.net/arch", "amd64"],          # general-amd64
              ["agentops.clush.net/delivery-build", "true"], # delivery-amd64, delivery-arm64
              ["rovr.dev/sandbox", "true"],                  # rovr-sandboxes: rovr-sandbox-cache is EFS
            ] : { key = taint[0], operator = "Equal", value = taint[1], effect = "NoSchedule" }
          ]
        }
      })
    }
  }

  # 공통 태그는 provider default_tags 로 적용됩니다. 여기에 Name 을 넣으면
  # 모듈이 계산한 Name(예: eks-demo-eks-irsa)을 덮어씁니다.
}
