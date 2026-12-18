resource "aws_instance" "api" {
  ami                         = var.ec2.ami_id
  instance_type               = var.ec2.instance_type
  subnet_id                   = aws_subnet.fleetops[var.ec2.subnet_key].id
  key_name                    = var.ec2.key_name
  associate_public_ip_address = var.ec2.associate_public_ip_address
  private_ip                  = var.ec2.private_ip
  source_dest_check           = var.ec2.source_dest_check
  ebs_optimized               = var.ec2.ebs_optimized
  monitoring                  = var.ec2.monitoring
  disable_api_termination     = var.ec2.disable_api_termination
  iam_instance_profile        = aws_iam_instance_profile.monitoring.name
  vpc_security_group_ids      = concat([aws_security_group.fleetops["ec2"].id], var.ec2.additional_security_group_ids)
  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = var.ec2.http_endpoint
    http_put_response_hop_limit = var.ec2.http_put_response_hop_limit
    instance_metadata_tags      = var.ec2.instance_metadata_tags
  }
  root_block_device {
    volume_type           = var.ec2.root_volume.volume_type
    volume_size           = var.ec2.root_volume.volume_size
    encrypted             = var.ec2.root_volume.encrypted
    kms_key_id            = var.ec2.root_volume.kms_key_id
    delete_on_termination = var.ec2.root_volume.delete_on_termination
    iops                  = var.ec2.root_volume.iops
    throughput            = var.ec2.root_volume.throughput
    tags                  = var.ec2.root_volume.tags
  }
  tags = var.ec2.tags
  lifecycle {
    prevent_destroy = true
    # Host bootstrap and non-root data volumes are not adopted by this root module.
    ignore_changes = [user_data, user_data_base64, ebs_block_device]
  }
}
