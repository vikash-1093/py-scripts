import boto3
import pandas as pd
import logging
from datetime import datetime
from botocore.exceptions import ClientError, NoCredentialsError, PartialCredentialsError

# Configure logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
logger = logging.getLogger(__name__)

# Constants
REGIONS = [
    ("US East (N. Virginia)", "us-east-1"),
    ("US East (Ohio)", "us-east-2"),
    ("US West (N. California)", "us-west-1"),
    ("US West (Oregon)", "us-west-2"),
    ("Asia Pacific (Hyderabad)", "ap-south-2"),
    ("Asia Pacific (Mumbai)", "ap-south-1"),
    ("Asia Pacific (Osaka)", "ap-northeast-3"),
    ("Asia Pacific (Seoul)", "ap-northeast-2"),
    ("Asia Pacific (Singapore)", "ap-southeast-1"),
    ("Asia Pacific (Sydney)", "ap-southeast-2"),
    ("Asia Pacific (Tokyo)", "ap-northeast-1"),
    ("Canada (Central)", "ca-central-1"),
    ("Europe (Frankfurt)", "eu-central-1"),
    ("Europe (Ireland)", "eu-west-1"),
    ("Europe (London)", "eu-west-2"),
    ("Europe (Paris)", "eu-west-3"),
    ("Europe (Stockholm)", "eu-north-1"),
    ("South America (São Paulo)", "sa-east-1")
]

def get_aws_profiles():
    """Retrieve available AWS profiles."""
    try:
        session = boto3.Session()
        profiles = session.available_profiles
        return profiles
    except Exception as e:
        logger.error(f"Error retrieving AWS profiles: {e}")
        return []

def fetch_nacl_details_for_region(profile, region):
    """Fetch NACL details for a specific region."""
    try:
        session = boto3.Session(profile_name=profile, region_name=region)
        ec2_client = session.client('ec2')
        
        logger.info(f"Fetching NACL details for region {region} under profile {profile}...")
        
        paginator = ec2_client.get_paginator('describe_network_acls')
        nacls = []
        
        for page in paginator.paginate():
            nacls.extend(page.get('NetworkAcls', []))
        
        return nacls
    
    except (ClientError, NoCredentialsError, PartialCredentialsError) as e:
        logger.error(f"Error for region {region} under profile {profile}: {e}")
        return []
    except Exception as e:
        logger.error(f"Unexpected error for region {region} under profile {profile}: {e}")
        return []

def process_nacls(nacls, region, profile):
    """Process NACLs to extract details and include unassociated NACLs."""
    data = []
    
    for nacl in nacls:
        nacl_id = nacl['NetworkAclId']
        vpc_id = nacl.get('VpcId')
        default_action = nacl.get('DefaultAction')
        is_default = nacl.get('IsDefault', False)
        tags = nacl.get('Tags', [])
        tag_str = ", ".join([f"{tag['Key']}:{tag['Value']}" for tag in tags])
        associations = nacl.get('Associations', [])

        # Handle NACLs with no associations
        if not associations:
            data.append({
                'Region': region,
                'Profile': profile,
                'NACL ID': nacl_id,
                'VPC ID': vpc_id,
                'Default Action': default_action,
                'Is Default': is_default,
                'Tags': tag_str,
                'Subnet ID': 'N/A',
                'Association ID': 'N/A',
                'Association State': 'N/A',
                'Direction': 'N/A',
                'Rule Number': 'N/A',
                'Protocol': 'N/A',
                'Port Range': 'N/A',
                'CIDR Block': 'N/A',
                'Rule Action': 'N/A',
                'Egress': 'N/A',
                'IPv6 CIDR Block': 'N/A',
                'Prefix List Id': 'N/A'
            })
        else:
            for assoc in associations:
                subnet_id = assoc.get('SubnetId')
                association_id = assoc.get('AssociationId')
                association_state = assoc.get('NetworkAclAssociationState')

                entries = nacl.get('Entries', [])
                inbound_rules = [entry for entry in entries if not entry['Egress']]
                outbound_rules = [entry for entry in entries if entry['Egress']]
                
                for entry in inbound_rules:
                    data.append({
                        'Region': region,
                        'Profile': profile,
                        'NACL ID': nacl_id,
                        'VPC ID': vpc_id,
                        'Default Action': default_action,
                        'Is Default': is_default,
                        'Tags': tag_str,
                        'Subnet ID': subnet_id,
                        'Association ID': association_id,
                        'Association State': association_state,
                        'Direction': 'Inbound',
                        'Rule Number': entry.get('RuleNumber'),
                        'Protocol': entry.get('Protocol'),
                        'Port Range': f"{entry.get('PortRange', {}).get('From', 'All')} - {entry.get('PortRange', {}).get('To', 'All')}",
                        'CIDR Block': entry.get('CidrBlock'),
                        'Rule Action': entry.get('RuleAction'),
                        'Egress': entry.get('Egress'),
                        'IPv6 CIDR Block': entry.get('Ipv6CidrBlock', 'N/A'),
                        'Prefix List Id': entry.get('PrefixListId', 'N/A')
                    })
                
                for entry in outbound_rules:
                    data.append({
                        'Region': region,
                        'Profile': profile,
                        'NACL ID': nacl_id,
                        'VPC ID': vpc_id,
                        'Default Action': default_action,
                        'Is Default': is_default,
                        'Tags': tag_str,
                        'Subnet ID': subnet_id,
                        'Association ID': association_id,
                        'Association State': association_state,
                        'Direction': 'Outbound',
                        'Rule Number': entry.get('RuleNumber'),
                        'Protocol': entry.get('Protocol'),
                        'Port Range': f"{entry.get('PortRange', {}).get('From', 'All')} - {entry.get('PortRange', {}).get('To', 'All')}",
                        'CIDR Block': entry.get('CidrBlock'),
                        'Rule Action': entry.get('RuleAction'),
                        'Egress': entry.get('Egress'),
                        'IPv6 CIDR Block': entry.get('Ipv6CidrBlock', 'N/A'),
                        'Prefix List Id': entry.get('PrefixListId', 'N/A')
                    })
    
    return data

def generate_summary(data):
    """Generate a summary of NACL counts by profile and region."""
    summary = []
    profiles = set(d['Profile'] for d in data)
    for profile in profiles:
        regions = set(d['Region'] for d in data if d['Profile'] == profile)
        total_nacls = len(set(d['NACL ID'] for d in data if d['Profile'] == profile))
        for region in regions:
            count = len([d for d in data if d['Profile'] == profile and d['Region'] == region])
            summary.append({
                'Profile': profile,
                'Region': region,
                'NACL Count': count
            })
        summary.append({
            'Profile': profile,
            'Region': 'Total',
            'NACL Count': total_nacls
        })
    return summary

def save_to_excel(data, summary, file_name):
    """Save the data and summary to an Excel file with NACL-wise and summary sheets."""
    try:
        if data:
            with pd.ExcelWriter(file_name, engine='openpyxl') as writer:
                nacls = set(d['NACL ID'] for d in data)
                for nacl_id in nacls:
                    nacl_data = [d for d in data if d['NACL ID'] == nacl_id]
                    df_nacl = pd.DataFrame(nacl_data)
                    sheet_name = nacl_id[:31]  # Excel sheet names are limited to 31 chars
                    df_nacl.to_excel(writer, sheet_name=sheet_name, index=False)
                
                # Write the summary sheet
                df_summary = pd.DataFrame(summary)
                df_summary.to_excel(writer, sheet_name='Summary', index=False)
                
            logger.info(f"NACL report saved to {file_name}.")
        else:
            logger.info("No NACL data to save.")
    except Exception as e:
        logger.error(f"Error saving data to Excel: {e}")

def main():
    """Main function to execute the script."""
    # Get AWS profiles
    profiles = get_aws_profiles()
    if not profiles:
        logger.error("No AWS profiles found.")
        return

    print("Available AWS Profiles:")
    for idx, profile in enumerate(profiles):
        print(f"{idx + 1}. {profile}")

    profile_idx = int(input("Select AWS profile by number: ")) - 1
    if profile_idx < 0 or profile_idx >= len(profiles):
        logger.error("Invalid profile selection.")
        return

    profile = profiles[profile_idx]

    # Provide AWS regions
    print("Available Regions:")
    for idx, (region_name, region_code) in enumerate(REGIONS):
        print(f"{idx + 1}. {region_name} ({region_code})")

    regions_input = input("Enter the numbers of the AWS regions you want to select (comma-separated, e.g., 1,3,5): ")
    selected_indices = [int(index.strip()) - 1 for index in regions_input.split(',') if index.strip().isdigit()]

    selected_regions = [REGIONS[idx][1] for idx in selected_indices if 0 <= idx < len(REGIONS)]
    if not selected_regions:
        logger.error("No valid regions selected.")
        return

    # Generate dynamic file name with AWS profile, regions, and current date
    date_str = datetime.now().strftime("%Y-%m-%d")
    regions_str = "_".join(selected_regions)
    file_name = f"nacl_report_{profile}_{regions_str}_{date_str}.xlsx"

    # Fetch and process NACL details for selected regions
    combined_data = []
    data_available = False
    for region in selected_regions:
        nacls = fetch_nacl_details_for_region(profile, region)
        if nacls:
            data_available = True
            combined_data.extend(process_nacls(nacls, region, profile))

    if data_available:
        summary = generate_summary(combined_data)
        save_to_excel(combined_data, summary, file_name)
    else:
        logger.info("No NACL data available to save.")

if __name__ == "__main__":
    main()
