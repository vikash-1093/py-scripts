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

def fetch_sg_details_for_region(profile, region):
    """Fetch security group details for a specific region."""
    try:
        session = boto3.Session(profile_name=profile, region_name=region)
        ec2_client = session.client('ec2')
        
        logger.info(f"Fetching security group details for region {region} under profile {profile}...")
        
        paginator = ec2_client.get_paginator('describe_security_groups')
        security_groups = []
        
        for page in paginator.paginate():
            security_groups.extend(page.get('SecurityGroups', []))
        
        return security_groups
    
    except (ClientError, NoCredentialsError, PartialCredentialsError) as e:
        logger.error(f"Error for region {region} under profile {profile}: {e}")
        return []
    except Exception as e:
        logger.error(f"Unexpected error for region {region} under profile {profile}: {e}")
        return []

def process_security_groups(security_groups, region, profile):
    """Process security groups to extract details."""
    data = []
    
    for sg in security_groups:
        sg_id = sg['GroupId']
        sg_name = sg.get('GroupName')
        vpc_id = sg.get('VpcId')
        description = sg.get('Description')
        tags = sg.get('Tags', [])
        tag_str = ", ".join([f"{tag['Key']}:{tag['Value']}" for tag in tags])
        inbound_rules = sg.get('IpPermissions', [])
        outbound_rules = sg.get('IpPermissionsEgress', [])
        
        data.extend(parse_rules(inbound_rules, 'Inbound', sg_id, sg_name, vpc_id, description, tag_str, region, profile))
        data.extend(parse_rules(outbound_rules, 'Outbound', sg_id, sg_name, vpc_id, description, tag_str, region, profile))
    
    return data

def parse_rules(rules, direction, sg_id, sg_name, vpc_id, description, tag_str, region, profile):
    """Parse inbound or outbound rules into a list of dictionaries."""
    parsed_data = []
    for rule in rules:
        for ip_range in rule.get('IpRanges', []):
            parsed_data.append({
                'Region': region,
                'Profile': profile,
                'SG ID': sg_id,
                'SG Name': sg_name,
                'VPC ID': vpc_id,
                'Description': description,
                'Tags': tag_str,
                'Direction': direction,
                'Protocol': rule.get('IpProtocol'),
                'Port Range': f"{rule.get('FromPort', 'All')} - {rule.get('ToPort', 'All')}",
                'CIDR Block': ip_range.get('CidrIp'),
                'IPv6 CIDR Block': ip_range.get('CidrIpv6', 'N/A')
            })
    return parsed_data

def generate_summary(data):
    """Generate a summary of security group counts by profile and region."""
    summary = []
    profiles = set(d['Profile'] for d in data)
    for profile in profiles:
        regions = set(d['Region'] for d in data if d['Profile'] == profile)
        total_sgs = len(set(d['SG ID'] for d in data if d['Profile'] == profile))
        for region in regions:
            count = len([d for d in data if d['Profile'] == profile and d['Region'] == region])
            summary.append({
                'Profile': profile,
                'Region': region,
                'SG Count': count
            })
        summary.append({
            'Profile': profile,
            'Region': 'Total',
            'SG Count': total_sgs
        })
    return summary

def save_to_excel(data, summary, file_name):
    """Save the data and summary to an Excel file with SG-wise and summary sheets."""
    try:
        if data:
            with pd.ExcelWriter(file_name, engine='openpyxl') as writer:
                sgs = set(d['SG ID'] for d in data)
                for sg_id in sgs:
                    sg_data = [d for d in data if d['SG ID'] == sg_id]
                    df_sg = pd.DataFrame(sg_data)
                    sheet_name = sg_id[:31]  # Excel sheet names are limited to 31 chars
                    df_sg.to_excel(writer, sheet_name=sheet_name, index=False)
                
                # Write the summary sheet
                df_summary = pd.DataFrame(summary)
                df_summary.to_excel(writer, sheet_name='Summary', index=False)
                
            logger.info(f"Security group report saved to {file_name}.")
        else:
            logger.info("No security group data to save.")
    except Exception as e:
        logger.error(f"Error saving data to Excel: {e}")

def get_user_selection(prompt, options):
    """Prompt the user to select an option from a list."""
    while True:
        try:
            print(prompt)
            for idx, option in enumerate(options):
                print(f"{idx + 1}. {option}")

            selection = input("Enter your choice (comma-separated): ")
            indices = [int(index.strip()) - 1 for index in selection.split(',') if index.strip().isdigit()]
            if all(0 <= idx < len(options) for idx in indices):
                return [options[idx] for idx in indices]
            else:
                logger.error("Invalid selection. Please try again.")
        except ValueError:
            logger.error("Invalid input. Please enter numbers only.")

def main():
    """Main function to execute the script."""
    # Get AWS profiles
    profiles = get_aws_profiles()
    if not profiles:
        logger.error("No AWS profiles found.")
        return

    profile = get_user_selection("Available AWS Profiles:", profiles)
    if not profile:
        logger.error("No valid profile selected.")
        return
    profile = profile[0]

    # Provide AWS regions
    region_names = [region_name for region_name, _ in REGIONS]
    region_codes = [region_code for _, region_code in REGIONS]
    selected_regions = get_user_selection("Available Regions:", region_names)
    selected_region_codes = [REGIONS[region_names.index(region)][1] for region in selected_regions]

    if not selected_region_codes:
        logger.error("No valid regions selected.")
        return

    # Generate dynamic file name with AWS profile, regions, and current date
    date_str = datetime.now().strftime("%Y-%m-%d")
    regions_str = "_".join(selected_region_codes)
    file_name = f"sg_report_{profile}_{regions_str}_{date_str}.xlsx"

    # Fetch and process security group details for selected regions
    combined_data = []
    data_available = False
    for region in selected_region_codes:
        security_groups = fetch_sg_details_for_region(profile, region)
        if security_groups:
            data_available = True
            combined_data.extend(process_security_groups(security_groups, region, profile))

    if data_available:
        summary = generate_summary(combined_data)
        save_to_excel(combined_data, summary, file_name)
    else:
        logger.info("No security group data available to save.")

if __name__ == "__main__":
    main()
